import crypto from 'crypto';
import bcrypt from 'bcryptjs';
import jwt, { SignOptions } from 'jsonwebtoken';
import { FastifyReply, FastifyRequest } from 'fastify';
import { config } from '../config';

export interface AuthUser {
  id: string;
  username: string;
}

declare module 'fastify' {
  interface FastifyRequest {
    authUser?: AuthUser;
  }
}

export async function hashPassword(password: string): Promise<string> {
  return bcrypt.hash(password, 10);
}

export async function verifyPassword(password: string, hash: string): Promise<boolean> {
  return bcrypt.compare(password, hash);
}

export function signAccessToken(user: AuthUser): string {
  const opts: SignOptions = {
    expiresIn: config.accessTokenTtl as SignOptions['expiresIn'],
  };
  return jwt.sign({ sub: user.id, username: user.username, type: 'access' }, config.jwtAccessSecret, opts);
}

export function verifyAccessToken(token: string): AuthUser | null {
  try {
    const decoded = jwt.verify(token, config.jwtAccessSecret) as {
      sub?: string;
      username?: string;
      type?: string;
    };
    if (!decoded || decoded.type !== 'access' || !decoded.sub || !decoded.username) {
      return null;
    }
    return { id: String(decoded.sub), username: String(decoded.username) };
  } catch {
    return null;
  }
}

export function generateRefreshToken(): string {
  return crypto.randomBytes(40).toString('hex');
}

export function hashToken(rawToken: string): string {
  return crypto.createHash('sha256').update(rawToken).digest('hex');
}

export async function requireAuth(request: FastifyRequest, reply: FastifyReply): Promise<void> {
  const header = request.headers.authorization || '';
  if (!header.startsWith('Bearer ')) {
    reply.code(401).send({ code: 401, message: '未登录或令牌缺失' });
    return;
  }
  const token = header.slice(7).trim();
  const user = verifyAccessToken(token);
  if (!user) {
    reply.code(401).send({ code: 401, message: '登录令牌无效或已过期' });
    return;
  }
  request.authUser = user;
}
