import Fastify, { FastifyInstance } from 'fastify';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import websocket from '@fastify/websocket';
import { query } from './db/pool';
import { registerAuthRoutes } from './routes/auth';
import { registerSocialRoutes } from './routes/social';
import { registerStatusRoutes } from './routes/status';
import { registerDMRoutes } from './routes/dm';
import { registerRoomRoutes } from './routes/rooms';
import { registerWebSocketRoutes } from './realtime/hub';
import { registerNeteaseProxyRoutes } from './routes/neteaseProxy';

export async function buildApp(options?: { logger?: boolean; disableRateLimit?: boolean }): Promise<FastifyInstance> {
  const app = Fastify({
    logger: options?.logger ?? false,
    trustProxy: true,
    bodyLimit: 2 * 1024 * 1024,
  });

  await app.register(cors, { origin: true, credentials: true });

  if (!options?.disableRateLimit) {
    await app.register(rateLimit, {
      max: 240,
      timeWindow: '1 minute',
    });
  }

  await app.register(websocket);

  app.get('/', async () => ({
    code: 200,
    status: 'ok',
    service: 'spotify-social-server',
    serverTimeMs: Date.now(),
  }));

  app.get('/health', async () => {
    await query('SELECT 1');
    return {
      code: 200,
      status: 'ok',
      service: 'spotify-social-server',
      serverTimeMs: Date.now(),
    };
  });

  // F6: Universal / Deep Link landing pages for room & profile invites
  app.get('/invite/room/:code', async (request, reply) => {
    const raw = String((request.params as { code: string }).code || '').replace(/[^A-Za-z0-9]/g, '').toUpperCase().slice(0, 12);
    const deepLink = `spmusic://room/${raw}`;
    reply.type('text/html; charset=utf-8').send(
      `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>加入一起听房间 · ${raw}</title><style>body{margin:0;background:#121212;color:#fff;font-family:-apple-system,BlinkMacSystemFont,sans-serif;display:flex;min-height:100vh;align-items:center;justify-content:center;padding:24px}.card{background:#1B1B1E;border:1px solid rgba(255,255,255,.1);border-radius:20px;padding:28px 24px;max-width:340px;width:100%;text-align:center}.code{font-size:28px;font-weight:700;letter-spacing:4px;color:#42CF94;margin:14px 0}.btn{display:block;background:#1ED760;color:#0B0B0C;font-weight:700;text-decoration:none;padding:14px;border-radius:999px;margin-top:20px}.sub{color:#B3B3B8;font-size:13px;line-height:1.5}</style></head><body><div class="card"><h2>🎧 邀请你一起听歌</h2><div class="code">${raw}</div><p class="sub">点击下方按钮直接唤起 App 加入房间，或在「一起听房间」输入上方邀请码。</p><a class="btn" href="${deepLink}">在 App 中加入房间</a></div></body></html>`,
    );
  });

  app.get('/invite/user/:username', async (request, reply) => {
    const raw = String((request.params as { username: string }).username || '').replace(/[^A-Za-z0-9_.-]/g, '').slice(0, 40);
    const deepLink = `spmusic://user/${raw}`;
    reply.type('text/html; charset=utf-8').send(
      `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>添加好友 · @${raw}</title><style>body{margin:0;background:#121212;color:#fff;font-family:-apple-system,BlinkMacSystemFont,sans-serif;display:flex;min-height:100vh;align-items:center;justify-content:center;padding:24px}.card{background:#1B1B1E;border:1px solid rgba(255,255,255,.1);border-radius:20px;padding:28px 24px;max-width:340px;width:100%;text-align:center}.handle{font-size:22px;font-weight:700;color:#42CF94;margin:14px 0}.btn{display:block;background:#1ED760;color:#0B0B0C;font-weight:700;text-decoration:none;padding:14px;border-radius:999px;margin-top:20px}.sub{color:#B3B3B8;font-size:13px;line-height:1.5}</style></head><body><div class="card"><h2>🎵 添加音乐好友</h2><div class="handle">@${raw}</div><p class="sub">在 App 中互相关注即可自动成为好友，解锁私聊与一起听。</p><a class="btn" href="${deepLink}">在 App 中打开主页</a></div></body></html>`,
    );
  });

  await registerAuthRoutes(app);
  await registerSocialRoutes(app);
  await registerStatusRoutes(app);
  await registerDMRoutes(app);
  await registerRoomRoutes(app);
  await registerWebSocketRoutes(app);
  await registerNeteaseProxyRoutes(app);

  return app;
}
