const fs = require('fs');
const os = require('os');
const path = require('path');

// Default to random China IP on Vercel overseas regions to avoid Netease risk control.
if (!process.env.ENABLE_RANDOM_CN_IP) {
  process.env.ENABLE_RANDOM_CN_IP = 'true';
}

// Ensure /tmp/anonymous_token exists BEFORE requiring @neteasecloudmusicapienhanced/api,
// because util/request.js reads it synchronously at module load time.
const tokenFile = path.resolve(os.tmpdir(), 'anonymous_token');
if (!fs.existsSync(tokenFile)) {
  fs.writeFileSync(tokenFile, '', 'utf-8');
}

const pkgDir = path.dirname(
  require.resolve('@neteasecloudmusicapienhanced/api/package.json'),
);
const express = require(require.resolve('express', { paths: [pkgDir, __dirname] }));
const decode = require(require.resolve('safe-decode-uri-component', { paths: [pkgDir, __dirname] }));
const generateConfig = require(path.join(pkgDir, 'generateConfig'));
const { getModulesDefinitions } = require(path.join(pkgDir, 'server'));
const request = require(path.join(pkgDir, 'util/request'));
const createOption = require(path.join(pkgDir, 'util/option.js'));
const { cookieToJson, getCookieHeader, hasCookie, generateRandomChineseIP } = require(
  path.join(pkgDir, 'util/index'),
);

const SPECIAL_ROUTES = {
  'daily_signin.js': '/daily_signin',
  'fm_trash.js': '/fm_trash',
  'personal_fm.js': '/personal_fm',
};

// Fix upstream login_qr_check.js ReferenceError & risk control (-462 on eapi).
async function fixedLoginQrCheck(query, reqFn) {
  const data = {
    key: query.key,
    type: 3,
  };
  try {
    const result = await reqFn(
      '/api/login/qrcode/client/login',
      data,
      createOption(query, 'weapi'),
    );
    const cookieList = Array.isArray(result && result.cookie) ? result.cookie : [];
    return {
      status: 200,
      body: {
        ...(result && result.body ? result.body : {}),
        cookie: cookieList.join(';'),
      },
      cookie: cookieList,
    };
  } catch (error) {
    const cookieList = Array.isArray(error && error.cookie) ? error.cookie : [];
    return {
      status: 200,
      body: {
        ...(error && error.body ? error.body : {}),
        cookie: cookieList.join(';'),
      },
      cookie: cookieList,
    };
  }
}

let appPromise = null;

async function buildApp() {
  if (!global.cnIp) {
    global.cnIp = generateRandomChineseIP();
  }
  try {
    await generateConfig();
  } catch (err) {
    console.warn('[VercelAPI] generateConfig warning:', err && err.message ? err.message : err);
  }

  const app = express();
  app.set('trust proxy', true);

  app.use((req, res, next) => {
    res.set({
      'Access-Control-Allow-Credentials': 'true',
      'Access-Control-Allow-Origin': req.headers.origin || '*',
      'Access-Control-Allow-Headers': 'X-Requested-With,Content-Type',
      'Access-Control-Allow-Methods': 'PUT,POST,GET,DELETE,OPTIONS',
      'Content-Type': 'application/json; charset=utf-8',
    });
    if (req.method === 'OPTIONS') {
      res.status(204).end();
      return;
    }
    next();
  });

  app.use((req, _, next) => {
    req.cookies = {};
    getCookieHeader(req.headers)
      .split(';')
      .forEach((pair) => {
        const crack = pair.indexOf('=');
        if (crack < 1 || crack === pair.length - 1) return;
        req.cookies[decode(pair.slice(0, crack)).trim()] = decode(
          pair.slice(crack + 1),
        ).trim();
      });
    next();
  });

  app.use(express.json({ limit: '10mb' }));
  app.use(express.urlencoded({ extended: false, limit: '10mb' }));

  app.get('/', (_, res) => {
    res.status(200).json({
      code: 200,
      status: 'ok',
      service: 'spotify-ncm-api',
      runtime: 'vercel-serverless',
    });
  });

  const moduleDefs = await getModulesDefinitions(
    path.join(pkgDir, 'module'),
    SPECIAL_ROUTES,
  );
  for (const def of moduleDefs) {
    if (def.route === '/login/qr/check') {
      def.module = fixedLoginQrCheck;
    }

    app.all(def.route, async (req, res) => {
      [req.query, req.body].forEach((item) => {
        if (item && typeof item.cookie === 'string') {
          item.cookie = cookieToJson(decode(item.cookie));
        }
      });

      const queryCookie = req.query && req.query.cookie;
      const bodyCookie = req.body && req.body.cookie;
      const cookie = hasCookie(bodyCookie)
        ? bodyCookie
        : hasCookie(queryCookie)
          ? queryCookie
          : req.cookies;

      const query = Object.assign({}, req.query, req.body, { cookie });

      try {
        const moduleResponse = await def.module(query, (...params) => {
          const obj = [...params];
          const options = obj[2] || {};
          let ip = options.randomCNIP ? global.cnIp : (req.ip || global.cnIp);
          if (typeof ip === 'string') {
            if (ip.startsWith('::ffff:')) ip = ip.slice(7);
            if (ip === '::1' || ip === '127.0.0.1' || !ip) ip = global.cnIp;
          }
          obj[2] = { ...options, ip };
          return request(...obj);
        });

        const cookies = moduleResponse.cookie;
        if (!query.noCookie && Array.isArray(cookies) && cookies.length > 0) {
          res.append(
            'Set-Cookie',
            cookies.map((c) => `${c}; SameSite=None; Secure`),
          );
        }
        if (moduleResponse.redirectUrl) {
          res.redirect(moduleResponse.status || 302, moduleResponse.redirectUrl);
          return;
        }
        res.status(moduleResponse.status || 200).send(moduleResponse.body);
      } catch (moduleResponse) {
        if (!moduleResponse || !moduleResponse.body) {
          res.status(404).send({ code: 404, data: null, msg: 'Not Found' });
          return;
        }
        if (moduleResponse.body.code == '301') {
          moduleResponse.body.msg = '需要登录';
        }
        if (!query.noCookie && Array.isArray(moduleResponse.cookie) && moduleResponse.cookie.length > 0) {
          res.append('Set-Cookie', moduleResponse.cookie);
        }
        res.status(moduleResponse.status || 500).send(moduleResponse.body);
      }
    });
  }

  return app;
}

function getApp() {
  if (!appPromise) {
    appPromise = buildApp().catch((err) => {
      appPromise = null;
      throw err;
    });
  }
  return appPromise;
}

module.exports = async (req, res) => {
  const app = await getApp();
  return app(req, res);
};
