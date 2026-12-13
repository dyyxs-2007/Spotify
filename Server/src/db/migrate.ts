import fs from 'fs';
import path from 'path';
import { getPool, closePool } from './pool';

export async function runMigrations(connectionString?: string): Promise<void> {
  const pool = getPool(connectionString);
  const candidateDirs = [
    path.join(__dirname, 'migrations'),
    path.resolve(process.cwd(), 'src/db/migrations'),
  ];
  const migrationsDir = candidateDirs.find((d) => fs.existsSync(d)) ?? candidateDirs[0];
  const files = fs
    .readdirSync(migrationsDir)
    .filter((f) => f.endsWith('.sql'))
    .sort();

  await pool.query(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      version TEXT PRIMARY KEY,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    );
  `);

  for (const file of files) {
    const existing = await pool.query('SELECT version FROM schema_migrations WHERE version = $1', [file]);
    if (existing.rowCount && existing.rowCount > 0) continue;
    const sql = fs.readFileSync(path.join(migrationsDir, file), 'utf-8');
    await pool.query('BEGIN');
    try {
      await pool.query(sql);
      await pool.query('INSERT INTO schema_migrations (version) VALUES ($1) ON CONFLICT DO NOTHING', [file]);
      await pool.query('COMMIT');
      console.log(`[migrate] applied ${file}`);
    } catch (err) {
      await pool.query('ROLLBACK');
      throw err;
    }
  }
}

if (require.main === module) {
  runMigrations()
    .then(async () => {
      console.log('[migrate] all migrations complete');
      await closePool();
    })
    .catch(async (err) => {
      console.error('[migrate] failed:', err);
      await closePool();
      process.exit(1);
    });
}
