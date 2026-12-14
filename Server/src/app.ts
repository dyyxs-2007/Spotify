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

  await registerAuthRoutes(app);
  await registerSocialRoutes(app);
  await registerStatusRoutes(app);
  await registerDMRoutes(app);
  await registerRoomRoutes(app);
  await registerWebSocketRoutes(app);
  await registerNeteaseProxyRoutes(app);

  return app;
}
