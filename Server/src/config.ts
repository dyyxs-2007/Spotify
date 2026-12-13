import dotenv from 'dotenv';
dotenv.config();

export const config = {
  port: Number(process.env.PORT || 3100),
  host: process.env.HOST || '0.0.0.0',
  databaseUrl: process.env.DATABASE_URL || 'postgres://localhost:5432/spotify_social',
  jwtAccessSecret: process.env.JWT_ACCESS_SECRET || 'spotify_dev_access_secret_change_in_prod_32chars',
  jwtRefreshSecret: process.env.JWT_REFRESH_SECRET || 'spotify_dev_refresh_secret_change_in_prod_32chars',
  accessTokenTtl: process.env.ACCESS_TOKEN_TTL || '15m',
  refreshTokenTtlDays: Number(process.env.REFRESH_TOKEN_TTL_DAYS || 30),
  nodeEnv: process.env.NODE_ENV || 'development',
};
