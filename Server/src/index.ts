import { config } from './config';
import { runMigrations } from './db/migrate';
import { buildApp } from './app';

async function main() {
  await runMigrations();
  const app = await buildApp({ logger: true });
  await app.listen({ port: config.port, host: config.host });
  console.log(`[Spotify Social Server] Listening on http://${config.host}:${config.port}`);
}

main().catch((err) => {
  console.error('[Spotify Social Server] Fatal startup error:', err);
  process.exit(1);
});
