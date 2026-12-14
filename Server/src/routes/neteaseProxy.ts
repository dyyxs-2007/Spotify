import { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import https from 'https';
import dns from 'dns';
import { LookupAddress } from 'dns';

const TARGET_HOST = 'music.api.yezau.com';
const FALLBACK_DNS_HOSTS = ['saas.181284.xyz', 'yezau.com'];
const FALLBACK_STATIC_IPS = ['104.21.56.51', '172.67.177.253'];
const CACHE_TTL_MS = 5 * 60 * 1000;

let cachedIps: string[] = [];
let cachedAt = 0;

let cachedAnonCookie = '';
let cachedAnonCookieAt = 0;
let anonCookieInFlight: Promise<string> | null = null;
const ANON_COOKIE_TTL_MS = 6 * 60 * 60 * 1000;

export function compactNeteaseCookie(raw: string): string {
  if (!raw || typeof raw !== 'string') return '';
  const wanted = new Set(['MUSIC_A', 'MUSIC_U', 'NMTID', '__csrf']);
  const map = new Map<string, string>();
  const parts = raw.replace(/;;+/g, ';').split(';');
  for (const part of parts) {
    const trimmed = part.trim();
    if (!trimmed) continue;
    const eqIdx = trimmed.indexOf('=');
    if (eqIdx <= 0) continue;
    const key = trimmed.slice(0, eqIdx).trim();
    const val = trimmed.slice(eqIdx + 1).trim();
    if (wanted.has(key) && val.length > 0) {
      map.set(key, val);
    }
  }
  const out: string[] = [];
  for (const [k, v] of map.entries()) {
    out.push(`${k}=${v}`);
  }
  return out.join('; ');
}

function getOrRefreshServerAnonCookie(forceRefresh = false): Promise<string> {
  if (!forceRefresh && cachedAnonCookie && Date.now() - cachedAnonCookieAt < ANON_COOKIE_TTL_MS) {
    return Promise.resolve(cachedAnonCookie);
  }
  if (anonCookieInFlight && !forceRefresh) {
    return anonCookieInFlight;
  }
  const run = (async () => {
    try {
      const ips = await resolveTargetIPv4List();
      for (let i = 0; i < Math.min(ips.length, 2); i++) {
        try {
          const res = await forwardToYezau('GET', `/register/anonimous?timestamp=${Date.now()}`, null, {}, ips[i]);
          if (res.statusCode >= 200 && res.statusCode < 300) {
            const json = JSON.parse(res.body.toString('utf8')) as { cookie?: string };
            const compact = compactNeteaseCookie(json.cookie || '');
            if (compact.length > 0) {
              cachedAnonCookie = compact;
              cachedAnonCookieAt = Date.now();
              return compact;
            }
          }
        } catch {
          // try next IP
        }
      }
    } finally {
      anonCookieInFlight = null;
    }
    return cachedAnonCookie;
  })();
  anonCookieInFlight = run;
  return run;
}

function resolve4WithTimeout(host: string, ms: number): Promise<string[]> {
  return new Promise((resolve, reject) => {
    let settled = false;
    const timer = setTimeout(() => {
      if (!settled) {
        settled = true;
        reject(new Error('DNS timeout'));
      }
    }, ms);
    dns.promises
      .resolve4(host)
      .then((addrs) => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          if (addrs.length > 0) resolve(addrs);
          else reject(new Error('Empty DNS'));
        }
      })
      .catch((err) => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          reject(err);
        }
      });
  });
}

async function resolveTargetIPv4List(): Promise<string[]> {
  if (cachedIps.length > 0 && Date.now() - cachedAt < CACHE_TTL_MS) {
    return cachedIps;
  }
  // 800ms 内尝试主域名，超时或 NXDOMAIN（国内分流 cf-cdn.mocn.top 失效）时立即回退 saas.181284.xyz / yezau.com
  for (const host of [TARGET_HOST, ...FALLBACK_DNS_HOSTS]) {
    try {
      const addrs = await resolve4WithTimeout(host, 800);
      if (addrs.length > 0) {
        cachedIps = addrs;
        cachedAt = Date.now();
        return cachedIps;
      }
    } catch {
      // try next candidate
    }
  }
  cachedIps = [...FALLBACK_STATIC_IPS];
  cachedAt = Date.now();
  return cachedIps;
}

const agentByIp = new Map<string, https.Agent>();

function getAgentForIp(resolvedIp: string): https.Agent {
  let agent = agentByIp.get(resolvedIp);
  if (!agent) {
    agent = new https.Agent({
      keepAlive: true,
      keepAliveMsecs: 15000,
      maxSockets: 24,
      servername: TARGET_HOST,
      lookup: (_hostname, options, cb) => {
        if (typeof options === 'object' && options !== null && options.all) {
          const list: LookupAddress[] = [{ address: resolvedIp, family: 4 }];
          cb(null, list);
        } else {
          cb(null, resolvedIp, 4);
        }
      },
    });
    agentByIp.set(resolvedIp, agent);
  }
  return agent;
}

function forwardToYezau(
  method: string,
  targetPathWithQuery: string,
  bodyBuffer: Buffer | null,
  headers: Record<string, string | string[] | undefined>,
  resolvedIp: string
): Promise<{ statusCode: number; contentType: string; body: Buffer }> {
  return new Promise((resolve, reject) => {
    const outHeaders: Record<string, string> = {
      Host: TARGET_HOST,
      Accept: 'application/json',
      'User-Agent': 'SpotifyiOS/1.0',
      'Accept-Encoding': 'identity',
    };
    if (typeof headers['content-type'] === 'string') {
      outHeaders['Content-Type'] = headers['content-type'];
    }
    if (bodyBuffer && bodyBuffer.length > 0) {
      outHeaders['Content-Length'] = String(bodyBuffer.length);
    }

    const req = https.request(
      {
        hostname: TARGET_HOST,
        port: 443,
        path: targetPathWithQuery,
        method,
        headers: outHeaders,
        servername: TARGET_HOST,
        agent: getAgentForIp(resolvedIp),
        timeout: 12000,
      },
      (res) => {
        const chunks: Buffer[] = [];
        res.on('data', (chunk: Buffer) => chunks.push(chunk));
        res.on('end', () => {
          resolve({
            statusCode: res.statusCode ?? 502,
            contentType: String(res.headers['content-type'] || 'application/json; charset=utf-8'),
            body: Buffer.concat(chunks),
          });
        });
      }
    );

    req.on('timeout', () => {
      req.destroy(new Error('Upstream Netease API timeout'));
    });
    req.on('error', reject);
    if (bodyBuffer && bodyBuffer.length > 0) {
      req.write(bodyBuffer);
    }
    req.end();
  });
}

export async function registerNeteaseProxyRoutes(app: FastifyInstance): Promise<void> {
  const sendToUpstream = async (
    method: string,
    targetSuffix: string,
    bodyBuf: Buffer | null,
    headers: Record<string, string | string[] | undefined>,
  ): Promise<{ statusCode: number; contentType: string; body: Buffer }> => {
    const ips = await resolveTargetIPv4List();
    let lastErr: unknown = null;
    for (let i = 0; i < Math.min(ips.length, 2); i++) {
      try {
        return await forwardToYezau(method, targetSuffix, bodyBuf, headers, ips[i]);
      } catch (err) {
        lastErr = err;
      }
    }
    cachedIps = [];
    cachedAt = 0;
    throw lastErr instanceof Error ? lastErr : new Error('Netease proxy error');
  };

  const handler = async (request: FastifyRequest, reply: FastifyReply) => {
    const rawUrl = request.raw.url || '/netease/';
    let suffix = rawUrl.replace(/^\/netease/, '') || '/';
    const parsedUrl = new URL(suffix, 'http://localhost');
    const isSongUrlEndpoint = parsedUrl.pathname === '/song/url/v1' || parsedUrl.pathname === '/song/url';

    let bodyObj: Record<string, unknown> | null = null;
    let bodyBuf: Buffer | null = null;
    const outHeaders: Record<string, string | string[] | undefined> = { ...request.headers };

    if (request.method !== 'GET' && request.method !== 'HEAD' && request.body != null) {
      if (Buffer.isBuffer(request.body)) {
        bodyBuf = request.body;
      } else if (typeof request.body === 'string') {
        bodyBuf = Buffer.from(request.body, 'utf8');
      } else if (typeof request.body === 'object') {
        bodyObj = { ...(request.body as Record<string, unknown>) };
      }
    }

    // Compact oversized client cookies and inject a valid server-side anonymous cookie for /song/url* when missing
    let hasUserLoginCookie = false;
    const queryCookie = parsedUrl.searchParams.get('cookie') || '';
    const bodyCookie = bodyObj && typeof bodyObj.cookie === 'string' ? bodyObj.cookie : '';
    const rawClientCookie = bodyCookie || queryCookie;
    const compactedClientCookie = compactNeteaseCookie(rawClientCookie);
    if (compactedClientCookie.includes('MUSIC_U=')) {
      hasUserLoginCookie = true;
    }

    const applyCookie = (cookieStr: string) => {
      if (!cookieStr) return;
      if (bodyObj) {
        bodyObj.cookie = cookieStr;
        parsedUrl.searchParams.delete('cookie');
      } else if (request.method === 'GET' && isSongUrlEndpoint) {
        // Send compact cookie cleanly via query
        parsedUrl.searchParams.set('cookie', cookieStr);
      } else if (queryCookie) {
        parsedUrl.searchParams.set('cookie', cookieStr);
      }
    };

    if (compactedClientCookie) {
      applyCookie(compactedClientCookie);
    } else if (isSongUrlEndpoint) {
      const serverCookie = await getOrRefreshServerAnonCookie(false);
      if (serverCookie) {
        applyCookie(serverCookie);
      }
    }

    const buildBodyBuffer = () => {
      if (bodyObj) {
        outHeaders['content-type'] = 'application/json; charset=utf-8';
        return Buffer.from(JSON.stringify(bodyObj), 'utf8');
      }
      return bodyBuf;
    };

    suffix = `${parsedUrl.pathname}${parsedUrl.search}`;

    try {
      let result = await sendToUpstream(request.method, suffix, buildBodyBuffer(), outHeaders);

      // If /song/url* returned an empty URL for an anonymous caller, refresh server anon cookie once and retry
      if (isSongUrlEndpoint && !hasUserLoginCookie && result.statusCode >= 200 && result.statusCode < 300) {
        try {
          const parsed = JSON.parse(result.body.toString('utf8')) as { data?: Array<{ url?: string | null }> };
          const firstUrl = parsed.data?.[0]?.url;
          if (!firstUrl) {
            const freshCookie = await getOrRefreshServerAnonCookie(true);
            if (freshCookie) {
              applyCookie(freshCookie);
              const retrySuffix = `${parsedUrl.pathname}${parsedUrl.search}`;
              const retryResult = await sendToUpstream(request.method, retrySuffix, buildBodyBuffer(), outHeaders);
              if (retryResult.statusCode >= 200 && retryResult.statusCode < 300) {
                result = retryResult;
              }
            }
          }
        } catch {
          // Non-JSON upstream body; return original response
        }
      }

      reply.code(result.statusCode).header('content-type', result.contentType).send(result.body);
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Netease proxy error';
      reply.code(502).send({ code: 502, message: msg });
    }
  };

  app.get('/netease/*', handler);
  app.post('/netease/*', handler);
}
