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
  const handler = async (request: FastifyRequest, reply: FastifyReply) => {
    const rawUrl = request.raw.url || '/netease/';
    const suffix = rawUrl.replace(/^\/netease/, '') || '/';
    let bodyBuf: Buffer | null = null;
    if (request.method !== 'GET' && request.method !== 'HEAD' && request.body != null) {
      if (Buffer.isBuffer(request.body)) {
        bodyBuf = request.body;
      } else if (typeof request.body === 'string') {
        bodyBuf = Buffer.from(request.body, 'utf8');
      } else {
        bodyBuf = Buffer.from(JSON.stringify(request.body), 'utf8');
      }
    }

    const ips = await resolveTargetIPv4List();
    let lastErr: unknown = null;
    for (let i = 0; i < Math.min(ips.length, 2); i++) {
      try {
        const result = await forwardToYezau(request.method, suffix, bodyBuf, request.headers, ips[i]);
        reply
          .code(result.statusCode)
          .header('content-type', result.contentType)
          .send(result.body);
        return;
      } catch (err) {
        lastErr = err;
      }
    }
    cachedIps = [];
    cachedAt = 0;
    const msg = lastErr instanceof Error ? lastErr.message : 'Netease proxy error';
    reply.code(502).send({ code: 502, message: msg });
  };

  app.get('/netease/*', handler);
  app.post('/netease/*', handler);
}
