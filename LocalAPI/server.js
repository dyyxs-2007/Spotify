const fs = require('fs');
const os = require('os');
const path = require('path');

const pkgDir = path.dirname(
  require.resolve('@neteasecloudmusicapienhanced/api/package.json'),
);
const generateConfig = require(path.join(pkgDir, 'generateConfig'));
const { serveNcmApi, getModulesDefinitions } = require(path.join(pkgDir, 'server'));
const createOption = require(path.join(pkgDir, 'util/option.js'));

const SPECIAL_ROUTES = {
  'daily_signin.js': '/daily_signin',
  'fm_trash.js': '/fm_trash',
  'personal_fm.js': '/personal_fm',
};

// Fix upstream login_qr_check.js ReferenceError when result.cookie is empty or
// when Netease returns QR status codes (800/801/802/803) via rejection.
async function fixedLoginQrCheck(query, request) {
  const data = {
    key: query.key,
    type: 3,
  };
  try {
    const result = await request(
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

async function start() {
  const tokenFile = path.resolve(os.tmpdir(), 'anonymous_token');
  if (!fs.existsSync(tokenFile)) {
    fs.writeFileSync(tokenFile, '', 'utf-8');
  }

  try {
    await generateConfig();
  } catch (err) {
    console.warn(
      '[LocalAPI] generateConfig warning (continuing startup):',
      err && err.message ? err.message : err,
    );
  }

  const moduleDefs = await getModulesDefinitions(
    path.join(pkgDir, 'module'),
    SPECIAL_ROUTES,
  );
  for (const def of moduleDefs) {
    if (def.route === '/login/qr/check') {
      def.module = fixedLoginQrCheck;
    }
  }

  await serveNcmApi({
    port: Number(process.env.PORT || 3000),
    host: process.env.HOST !== undefined ? process.env.HOST : '',
    checkVersion: false,
    moduleDefs,
  });
}

start().catch((err) => {
  console.error('[LocalAPI] Failed to start:', err);
  process.exit(1);
});
