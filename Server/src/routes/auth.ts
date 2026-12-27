import crypto from 'crypto';
import { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { config } from '../config';
import { query, withTransaction } from '../db/pool';
import {
  generateRefreshToken,
  hashPassword,
  hashToken,
  requireAuth,
  signAccessToken,
  verifyPassword,
} from '../utils/auth';
import { formatActiveStatus, formatVisibleNowPlaying, sanitizeText, TrackPayload } from '../utils/sanitize';
import { realtimeHub } from '../realtime/hub';

function generateRecoveryCode(): string {
  const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  const bytes = crypto.randomBytes(8);
  let raw = '';
  for (let i = 0; i < 8; i++) {
    raw += alphabet[bytes[i] % alphabet.length];
  }
  return `SPFY-${raw.slice(0, 4)}-${raw.slice(4, 8)}`;
}

function normalizeRecoveryCode(code: string): string {
  return code.toUpperCase().replace(/[^A-Z0-9]/g, '');
}

function normalizeSecurityAnswer(answer: string): string {
  return answer.trim().toLowerCase().replace(/\s+/g, ' ');
}

const RegisterSchema = z.object({
  username: z
    .string()
    .trim()
    .min(3, '用户名至少 3 个字符')
    .max(24, '用户名最多 24 个字符')
    .regex(/^[a-zA-Z0-9_.-]+$/, '用户名只能包含字母、数字、下划线、点或连字符'),
  password: z.string().min(6, '密码至少 6 位').max(128),
  nickname: z.string().trim().min(1).max(32).optional(),
  email: z.string().trim().email('邮箱格式不正确').optional().or(z.literal('')),
  deviceName: z.string().trim().max(64).optional(),
  securityQuestion: z.string().trim().max(120).optional().or(z.literal('')),
  securityAnswer: z.string().trim().max(120).optional().or(z.literal('')),
});

const LoginSchema = z.object({
  account: z.string().trim().min(1, '请输入用户名或邮箱'),
  password: z.string().min(1, '请输入密码'),
  deviceName: z.string().trim().max(64).optional(),
});

const UpdateMeSchema = z.object({
  nickname: z.string().trim().min(1).max(32).optional(),
  bio: z.string().trim().max(200).optional(),
  avatarUrl: z.string().trim().max(500).nullable().optional(),
});

interface FullUserRow {
  id: string;
  username: string;
  email: string | null;
  nickname: string;
  avatar_url: string | null;
  banner_url: string | null;
  bio: string;
  status_hidden?: boolean | null;
  security_question?: string | null;
  last_seen_at: Date;
  created_at: Date;
  status_emoji: string | null;
  status_text: string | null;
  status_is_busy: boolean | null;
  status_expires_at: Date | null;
  np_track: TrackPayload | null;
  np_is_playing: boolean | null;
  np_position_ms: number | null;
  np_visibility: string | null;
  np_incognito: boolean | null;
  np_updated_at: Date | null;
  following_count?: string;
  followers_count?: string;
  friends_count?: string;
  is_following?: boolean;
  is_followed_by?: boolean;
  active_room_id?: string | null;
  active_room_name?: string | null;
}

export async function issueSessionTokens(userId: string, username: string, deviceName = 'iOS') {
  const accessToken = signAccessToken({ id: userId, username });
  const refreshToken = generateRefreshToken();
  const tokenHash = hashToken(refreshToken);
  const expiresAt = new Date(Date.now() + config.refreshTokenTtlDays * 24 * 3600 * 1000);
  await query(
    `INSERT INTO refresh_tokens (user_id, token_hash, device_name, expires_at)
     VALUES ($1, $2, $3, $4)`,
    [userId, tokenHash, deviceName, expiresAt],
  );
  return { accessToken, refreshToken, expiresAt: expiresAt.toISOString() };
}

export function formatUserProfile(row: FullUserRow, viewerId: string) {
  const isSelf = String(row.id) === String(viewerId);
  const isFollowing = Boolean(row.is_following);
  const isFollowedBy = Boolean(row.is_followed_by);
  const isFriend = !isSelf && isFollowing && isFollowedBy;
  const relation = isSelf ? 'self' : isFriend ? 'friend' : isFollowing ? 'follower' : 'other';
  const nowPlaying = formatVisibleNowPlaying(row, relation);
  const online = realtimeHub.isUserOnline(row.id);

  return {
    id: String(row.id),
    username: row.username,
    email: isSelf ? row.email : undefined,
    nickname: row.nickname,
    avatarUrl: row.avatar_url || null,
    bannerUrl: row.banner_url || null,
    bio: row.bio || '',
    online,
    lastSeenAt: row.last_seen_at ? new Date(row.last_seen_at).toISOString() : null,
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : null,
    status: formatActiveStatus(row, isSelf),
    statusHidden: isSelf ? Boolean(row.status_hidden) : undefined,
    hasSecurityQuestion: isSelf ? Boolean(row.security_question && row.security_question.trim().length > 0) : undefined,
    securityQuestion: isSelf ? (row.security_question || null) : undefined,
    nowPlaying,
    nowPlayingVisibility: isSelf ? row.np_visibility || 'friends' : undefined,
    incognito: isSelf ? Boolean(row.np_incognito) : undefined,
    followingCount: row.following_count !== undefined ? Number(row.following_count) : undefined,
    followersCount: row.followers_count !== undefined ? Number(row.followers_count) : undefined,
    friendsCount: row.friends_count !== undefined ? Number(row.friends_count) : undefined,
    isSelf,
    isFollowing,
    isFollowedBy,
    isFriend,
    activeRoomId: row.active_room_id ? String(row.active_room_id) : null,
    activeRoomName: row.active_room_name || null,
  };
}

export async function fetchUserWithProfile(targetId: string, viewerId: string): Promise<FullUserRow | null> {
  const res = await query<FullUserRow>(
    `SELECT u.id::text AS id, u.username, u.email, u.nickname, u.avatar_url, u.banner_url, u.bio,
            u.status_hidden, u.security_question,
            u.last_seen_at, u.created_at,
            us.emoji AS status_emoji, us.text AS status_text, us.is_busy AS status_is_busy, us.expires_at AS status_expires_at,
            np.track AS np_track, np.is_playing AS np_is_playing, np.position_ms AS np_position_ms,
            np.visibility AS np_visibility, np.incognito AS np_incognito, np.updated_at AS np_updated_at,
            (SELECT COUNT(*) FROM follows f WHERE f.follower_id = u.id)::text AS following_count,
            (SELECT COUNT(*) FROM follows f WHERE f.followee_id = u.id)::text AS followers_count,
            (SELECT COUNT(*) FROM follows f1
             JOIN follows f2 ON f1.followee_id = f2.follower_id AND f1.follower_id = f2.followee_id
             WHERE f1.follower_id = u.id)::text AS friends_count,
            EXISTS(SELECT 1 FROM follows f WHERE f.follower_id = $2 AND f.followee_id = u.id) AS is_following,
            EXISTS(SELECT 1 FROM follows f WHERE f.follower_id = u.id AND f.followee_id = $2) AS is_followed_by,
            (SELECT r.id::text FROM room_members rm JOIN rooms r ON r.id = rm.room_id
             WHERE rm.user_id = u.id AND rm.left_at IS NULL AND r.closed_at IS NULL
             ORDER BY rm.joined_at DESC LIMIT 1) AS active_room_id,
            (SELECT r.name FROM room_members rm JOIN rooms r ON r.id = rm.room_id
             WHERE rm.user_id = u.id AND rm.left_at IS NULL AND r.closed_at IS NULL
             ORDER BY rm.joined_at DESC LIMIT 1) AS active_room_name
     FROM users u
     LEFT JOIN user_status us ON us.user_id = u.id
     LEFT JOIN now_playing np ON np.user_id = u.id
     WHERE u.id = $1`,
    [targetId, viewerId],
  );
  return res.rows[0] || null;
}

export async function registerAuthRoutes(app: FastifyInstance): Promise<void> {
  app.post('/api/auth/register', async (request, reply) => {
    const parsed = RegisterSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '参数无效' });
    }
    const { username, password, deviceName } = parsed.data;
    const usernameLower = username.toLowerCase();
    const email = parsed.data.email ? parsed.data.email.toLowerCase() : null;
    const nickname = sanitizeText(parsed.data.nickname || username);

    const existing = await query<{ id: string }>(
      `SELECT id::text AS id FROM users WHERE username_lower = $1 OR ($2::text IS NOT NULL AND LOWER(email) = $2)`,
      [usernameLower, email],
    );
    if (existing.rowCount && existing.rowCount > 0) {
      return reply.code(409).send({ code: 409, message: '用户名或邮箱已被注册' });
    }

    const passwordHash = await hashPassword(password);
    const recoveryCode = generateRecoveryCode();
    const recoveryCodeHash = hashToken(normalizeRecoveryCode(recoveryCode));
    const secQuestion = parsed.data.securityQuestion ? sanitizeText(parsed.data.securityQuestion) : '';
    const secAnswer = parsed.data.securityAnswer ? normalizeSecurityAnswer(parsed.data.securityAnswer) : '';
    const securityQuestionVal = secQuestion && secAnswer ? secQuestion : null;
    const securityAnswerHashVal = secQuestion && secAnswer ? await hashPassword(secAnswer) : null;

    const created = await withTransaction(async (client) => {
      const ins = await client.query<{ id: string; username: string }>(
        `INSERT INTO users (username, username_lower, email, password_hash, nickname, recovery_code_hash, security_question, security_answer_hash)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
         RETURNING id::text AS id, username`,
        [
          username,
          usernameLower,
          email,
          passwordHash,
          nickname,
          recoveryCodeHash,
          securityQuestionVal,
          securityAnswerHashVal,
        ],
      );
      const userId = ins.rows[0].id;
      await client.query(`INSERT INTO user_status (user_id) VALUES ($1) ON CONFLICT DO NOTHING`, [userId]);
      await client.query(`INSERT INTO now_playing (user_id) VALUES ($1) ON CONFLICT DO NOTHING`, [userId]);
      return ins.rows[0];
    });

    const tokens = await issueSessionTokens(created.id, created.username, deviceName || 'iOS');
    const row = await fetchUserWithProfile(created.id, created.id);
    return reply.code(201).send({
      code: 200,
      user: row ? formatUserProfile(row, created.id) : { id: created.id, username: created.username, nickname },
      recoveryCode,
      ...tokens,
    });
  });

  app.post('/api/auth/login', async (request, reply) => {
    const parsed = LoginSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '参数无效' });
    }
    const accountLower = parsed.data.account.toLowerCase();
    const res = await query<{ id: string; username: string; password_hash: string }>(
      `SELECT id::text AS id, username, password_hash FROM users
       WHERE username_lower = $1 OR LOWER(email) = $1`,
      [accountLower],
    );
    const found = res.rows[0];
    if (!found || !(await verifyPassword(parsed.data.password, found.password_hash))) {
      return reply.code(401).send({ code: 401, message: '用户名或密码不正确' });
    }

    await query(`UPDATE users SET last_seen_at = NOW() WHERE id = $1`, [found.id]);
    const tokens = await issueSessionTokens(found.id, found.username, parsed.data.deviceName || 'iOS');
    const row = await fetchUserWithProfile(found.id, found.id);
    return reply.send({
      code: 200,
      user: row ? formatUserProfile(row, found.id) : { id: found.id, username: found.username },
      ...tokens,
    });
  });

  app.post('/api/auth/refresh', async (request, reply) => {
    const body = (request.body || {}) as { refreshToken?: string; deviceName?: string };
    const raw = typeof body.refreshToken === 'string' ? body.refreshToken.trim() : '';
    if (!raw) {
      return reply.code(400).send({ code: 400, message: '缺少 refreshToken' });
    }
    const tokenHash = hashToken(raw);
    const consumed = await withTransaction(async (client) => {
      const upd = await client.query<{ id: string; user_id: string; username: string }>(
        `UPDATE refresh_tokens rt
         SET revoked_at = NOW()
         FROM users u
         WHERE rt.user_id = u.id
           AND rt.token_hash = $1
           AND rt.revoked_at IS NULL
           AND rt.expires_at > NOW()
         RETURNING rt.id::text AS id, rt.user_id::text AS user_id, u.username`,
        [tokenHash],
      );
      return upd.rows[0] || null;
    });
    if (!consumed) {
      return reply.code(401).send({ code: 401, message: '刷新令牌已失效，请重新登录' });
    }

    const tokens = await issueSessionTokens(consumed.user_id, consumed.username, body.deviceName || 'iOS');
    return reply.send({ code: 200, ...tokens });
  });

  app.post('/api/auth/logout', async (request, reply) => {
    const body = (request.body || {}) as { refreshToken?: string };
    if (typeof body.refreshToken === 'string' && body.refreshToken.trim()) {
      await query(`UPDATE refresh_tokens SET revoked_at = NOW() WHERE token_hash = $1`, [
        hashToken(body.refreshToken.trim()),
      ]);
    }
    return reply.send({ code: 200, message: '已退出登录' });
  });

  // Lookup password recovery options (security question vs legacy recovery code)
  app.get('/api/auth/recovery-options', async (request, reply) => {
    const account = String(((request.query || {}) as { account?: string }).account || '').trim();
    if (!account) {
      return reply.code(400).send({ code: 400, message: '请输入用户名或邮箱' });
    }
    const accountLower = account.toLowerCase();
    const res = await query<{ security_question: string | null; recovery_code_hash: string | null }>(
      `SELECT security_question, recovery_code_hash FROM users WHERE username_lower = $1 OR LOWER(email) = $1`,
      [accountLower],
    );
    const user = res.rows[0];
    if (!user) {
      return reply.code(404).send({ code: 404, message: '未找到该账号，请检查用户名或邮箱' });
    }
    return reply.send({
      code: 200,
      exists: true,
      hasSecurityQuestion: Boolean(user.security_question && user.security_question.trim().length > 0),
      securityQuestion: user.security_question || null,
      hasRecoveryCode: Boolean(user.recovery_code_hash),
    });
  });

  // Set or update security question while logged in
  const SecurityQuestionSchema = z.object({
    password: z.string().min(1, '请输入当前密码'),
    securityQuestion: z.string().trim().min(2, '请选择或输入密保问题').max(120),
    securityAnswer: z.string().trim().min(1, '请输入密保答案').max(120),
  });

  app.put('/api/auth/security-question', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = SecurityQuestionSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '参数无效' });
    }
    const uid = request.authUser!.id;
    const res = await query<{ password_hash: string }>(`SELECT password_hash FROM users WHERE id = $1`, [uid]);
    const row = res.rows[0];
    if (!row || !(await verifyPassword(parsed.data.password, row.password_hash))) {
      return reply.code(401).send({ code: 401, message: '当前密码不正确' });
    }
    const question = sanitizeText(parsed.data.securityQuestion);
    const answerHash = await hashPassword(normalizeSecurityAnswer(parsed.data.securityAnswer));
    await query(
      `UPDATE users SET security_question = $1, security_answer_hash = $2, updated_at = NOW() WHERE id = $3`,
      [question, answerHash, uid],
    );
    const updated = await fetchUserWithProfile(uid, uid);
    return reply.send({
      code: 200,
      message: '密保问题已设置',
      user: updated ? formatUserProfile(updated, uid) : null,
    });
  });

  // Reset password using EITHER security question answer OR legacy recovery code
  const ResetPasswordSchema = z
    .object({
      account: z.string().trim().min(1, '请输入用户名或邮箱'),
      securityAnswer: z.string().trim().max(120).optional(),
      recoveryCode: z.string().trim().max(40).optional(),
      newPassword: z.string().min(6, '新密码至少 6 位').max(100),
    })
    .refine(
      (data) => Boolean((data.securityAnswer && data.securityAnswer.length > 0) || (data.recoveryCode && data.recoveryCode.length >= 6)),
      { message: '请输入密保答案或恢复码' },
    );

  app.post('/api/auth/reset-password', async (request, reply) => {
    const parsed = ResetPasswordSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '参数无效' });
    }
    const accountLower = parsed.data.account.toLowerCase();
    const res = await query<{ id: string; recovery_code_hash: string | null; security_answer_hash: string | null }>(
      `SELECT id::text AS id, recovery_code_hash, security_answer_hash FROM users WHERE username_lower = $1 OR LOWER(email) = $1`,
      [accountLower],
    );
    const user = res.rows[0];
    if (!user) {
      return reply.code(401).send({ code: 401, message: '账号或验证信息不正确' });
    }

    let verified = false;
    if (parsed.data.securityAnswer && parsed.data.securityAnswer.length > 0) {
      if (user.security_answer_hash) {
        verified = await verifyPassword(normalizeSecurityAnswer(parsed.data.securityAnswer), user.security_answer_hash);
      }
      if (!verified) {
        return reply.code(401).send({ code: 401, message: '密保答案不正确' });
      }
    } else if (parsed.data.recoveryCode && parsed.data.recoveryCode.length >= 6) {
      const submittedHash = hashToken(normalizeRecoveryCode(parsed.data.recoveryCode));
      verified = Boolean(user.recovery_code_hash && user.recovery_code_hash === submittedHash);
      if (!verified) {
        return reply.code(401).send({ code: 401, message: '账号或恢复码不正确' });
      }
    }

    const nextHash = await hashPassword(parsed.data.newPassword);
    const newRecoveryCode = generateRecoveryCode();
    const newRecoveryHash = hashToken(normalizeRecoveryCode(newRecoveryCode));
    await withTransaction(async (client) => {
      await client.query(
        `UPDATE users SET password_hash = $1, recovery_code_hash = $2, updated_at = NOW() WHERE id = $3`,
        [nextHash, newRecoveryHash, user.id],
      );
      await client.query(`UPDATE refresh_tokens SET revoked_at = NOW() WHERE user_id = $1 AND revoked_at IS NULL`, [
        user.id,
      ]);
    });
    return reply.send({
      code: 200,
      message: '密码已重置，请使用新密码登录',
      recoveryCode: newRecoveryCode,
    });
  });

  // Change password while logged in
  const ChangePasswordSchema = z.object({
    oldPassword: z.string().min(1, '请输入当前密码'),
    newPassword: z.string().min(6, '新密码至少 6 位').max(100),
  });

  app.post('/api/auth/change-password', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = ChangePasswordSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '参数无效' });
    }
    const uid = request.authUser!.id;
    const res = await query<{ password_hash: string }>(`SELECT password_hash FROM users WHERE id = $1`, [uid]);
    const row = res.rows[0];
    if (!row || !(await verifyPassword(parsed.data.oldPassword, row.password_hash))) {
      return reply.code(401).send({ code: 401, message: '当前密码不正确' });
    }
    const nextHash = await hashPassword(parsed.data.newPassword);
    await query(`UPDATE users SET password_hash = $1, updated_at = NOW() WHERE id = $2`, [nextHash, uid]);
    return reply.send({ code: 200, message: '密码修改成功' });
  });

  // Regenerate recovery code while logged in
  app.post('/api/auth/recovery-code/reset', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const recoveryCode = generateRecoveryCode();
    const recoveryHash = hashToken(normalizeRecoveryCode(recoveryCode));
    await query(`UPDATE users SET recovery_code_hash = $1, updated_at = NOW() WHERE id = $2`, [recoveryHash, uid]);
    return reply.send({ code: 200, recoveryCode, message: '已生成新的账户恢复码，请妥善保存' });
  });

  // Upload custom avatar (base64 JPEG/PNG <= 450KB)
  const UploadAvatarSchema = z.object({
    imageBase64: z.string().min(16, '图片数据无效'),
    mimeType: z.enum(['image/jpeg', 'image/png', 'image/webp']).optional().default('image/jpeg'),
  });

  app.post('/api/users/me/avatar', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = UploadAvatarSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '头像数据无效' });
    }
    const rawB64 = parsed.data.imageBase64.replace(/^data:image\/[a-zA-Z0-9.+-]+;base64,/, '');
    const buf = Buffer.from(rawB64, 'base64');
    if (buf.length < 32 || buf.length > 450 * 1024) {
      return reply.code(400).send({ code: 400, message: '头像图片大小需在 450KB 以内' });
    }
    const uid = request.authUser!.id;
    const avatarUrl = `/api/users/${uid}/avatar?v=${Date.now()}`;
    await query(
      `UPDATE users SET avatar_bytes = $1, avatar_mime = $2, avatar_url = $3, updated_at = NOW() WHERE id = $4`,
      [buf, parsed.data.mimeType, avatarUrl, uid],
    );
    const row = await fetchUserWithProfile(uid, uid);
    return reply.send({ code: 200, user: row ? formatUserProfile(row, uid) : null });
  });

  app.delete('/api/users/me/avatar', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    await query(
      `UPDATE users SET avatar_bytes = NULL, avatar_mime = NULL, avatar_url = NULL, updated_at = NOW() WHERE id = $1`,
      [uid],
    );
    const row = await fetchUserWithProfile(uid, uid);
    return reply.send({ code: 200, user: row ? formatUserProfile(row, uid) : null });
  });

  app.get('/api/users/:id/avatar', async (request, reply) => {
    const targetId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(targetId)) {
      return reply.code(400).send({ code: 400, message: '无效的用户 ID' });
    }
    const res = await query<{ avatar_bytes: Buffer | null; avatar_mime: string | null }>(
      `SELECT avatar_bytes, avatar_mime FROM users WHERE id = $1`,
      [targetId],
    );
    const row = res.rows[0];
    if (!row || !row.avatar_bytes) {
      return reply.code(404).send({ code: 404, message: '未设置自定义头像' });
    }
    reply.header('Content-Type', row.avatar_mime || 'image/jpeg');
    reply.header('Cache-Control', 'public, max-age=86400');
    return reply.send(row.avatar_bytes);
  });

  // Upload custom profile header banner (base64 JPEG/PNG/WebP <= 900KB)
  app.post('/api/users/me/banner', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = UploadAvatarSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '背景图数据无效' });
    }
    const rawB64 = parsed.data.imageBase64.replace(/^data:image\/[a-zA-Z0-9.+-]+;base64,/, '');
    const buf = Buffer.from(rawB64, 'base64');
    if (buf.length < 32 || buf.length > 900 * 1024) {
      return reply.code(400).send({ code: 400, message: '背景图片大小需在 900KB 以内' });
    }
    const uid = request.authUser!.id;
    const bannerUrl = `/api/users/${uid}/banner?v=${Date.now()}`;
    await query(
      `UPDATE users SET banner_bytes = $1, banner_mime = $2, banner_url = $3, updated_at = NOW() WHERE id = $4`,
      [buf, parsed.data.mimeType, bannerUrl, uid],
    );
    const row = await fetchUserWithProfile(uid, uid);
    return reply.send({ code: 200, user: row ? formatUserProfile(row, uid) : null });
  });

  app.delete('/api/users/me/banner', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    await query(
      `UPDATE users SET banner_bytes = NULL, banner_mime = NULL, banner_url = NULL, updated_at = NOW() WHERE id = $1`,
      [uid],
    );
    const row = await fetchUserWithProfile(uid, uid);
    return reply.send({ code: 200, user: row ? formatUserProfile(row, uid) : null });
  });

  app.get('/api/users/:id/banner', async (request, reply) => {
    const targetId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(targetId)) {
      return reply.code(400).send({ code: 400, message: '无效的用户 ID' });
    }
    const res = await query<{ banner_bytes: Buffer | null; banner_mime: string | null }>(
      `SELECT banner_bytes, banner_mime FROM users WHERE id = $1`,
      [targetId],
    );
    const row = res.rows[0];
    if (!row || !row.banner_bytes) {
      return reply.code(404).send({ code: 404, message: '未设置主页背景' });
    }
    reply.header('Content-Type', row.banner_mime || 'image/jpeg');
    reply.header('Cache-Control', 'public, max-age=86400');
    return reply.send(row.banner_bytes);
  });

  // Cloud library snapshot sync (liked tracks, playlists, followed artists, saved collections)
  app.get('/api/users/me/library', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const res = await query<{ library_snapshot: unknown; library_updated_at: Date | null }>(
      `SELECT library_snapshot, library_updated_at FROM users WHERE id = $1`,
      [uid],
    );
    const row = res.rows[0];
    return reply.send({
      code: 200,
      library: row?.library_snapshot || null,
      updatedAt: row?.library_updated_at ? new Date(row.library_updated_at).toISOString() : null,
    });
  });

  app.put('/api/users/me/library', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const body = (request.body || {}) as { library?: unknown };
    const snapshot = body.library && typeof body.library === 'object' ? body.library : null;
    if (!snapshot) {
      return reply.code(400).send({ code: 400, message: '音乐库数据无效' });
    }
    const serialized = JSON.stringify(snapshot);
    if (serialized.length > 1500 * 1024) {
      return reply.code(400).send({ code: 400, message: '音乐库同步数据过大' });
    }
    const res = await query<{ library_updated_at: Date }>(
      `UPDATE users SET library_snapshot = $1::jsonb, library_updated_at = NOW(), updated_at = NOW()
       WHERE id = $2
       RETURNING library_updated_at`,
      [serialized, uid],
    );
    return reply.send({
      code: 200,
      updatedAt: res.rows[0]?.library_updated_at ? new Date(res.rows[0].library_updated_at).toISOString() : new Date().toISOString(),
    });
  });

  app.get('/api/users/me', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const row = await fetchUserWithProfile(uid, uid);
    if (!row) return reply.code(404).send({ code: 404, message: '用户不存在' });

    const unreadRes = await query<{ total_unread: string }>(
      `SELECT COALESCE(SUM(cnt), 0)::text AS total_unread FROM (
         SELECT COUNT(*) AS cnt
         FROM conversation_members cm
         JOIN conversations c ON c.id = cm.conversation_id AND c.type = 'dm'
         JOIN conversation_members peer ON peer.conversation_id = c.id AND peer.user_id <> $1
         JOIN messages m ON m.conversation_id = c.id
         WHERE cm.user_id = $1
           AND m.id > cm.last_read_message_id
           AND m.sender_id <> $1
           AND m.recalled_at IS NULL
           AND NOT EXISTS (
             SELECT 1 FROM blocks b
             WHERE (b.blocker_id = $1 AND b.blocked_id = peer.user_id)
                OR (b.blocker_id = peer.user_id AND b.blocked_id = $1)
           )
       ) sub`,
      [uid],
    );

    return reply.send({
      code: 200,
      user: {
        ...formatUserProfile(row, uid),
        unreadCount: Number(unreadRes.rows[0]?.total_unread || 0),
      },
    });
  });

  app.patch('/api/users/me', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = UpdateMeSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '参数无效' });
    }
    const uid = request.authUser!.id;
    const updates: string[] = [];
    const values: unknown[] = [];
    let idx = 1;

    if (parsed.data.nickname !== undefined) {
      updates.push(`nickname = $${idx++}`);
      values.push(sanitizeText(parsed.data.nickname));
    }
    if (parsed.data.bio !== undefined) {
      updates.push(`bio = $${idx++}`);
      values.push(sanitizeText(parsed.data.bio));
    }
    if (parsed.data.avatarUrl !== undefined) {
      updates.push(`avatar_url = $${idx++}`);
      values.push(parsed.data.avatarUrl);
    }
    if (updates.length > 0) {
      updates.push(`updated_at = NOW()`);
      values.push(uid);
      await query(`UPDATE users SET ${updates.join(', ')} WHERE id = $${idx}`, values);
    }
    const row = await fetchUserWithProfile(uid, uid);
    return reply.send({ code: 200, user: row ? formatUserProfile(row, uid) : null });
  });

  app.get('/api/users/search', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const q = String(((request.query || {}) as { q?: string }).q || '').trim();
    const limit = Math.min(30, Math.max(1, Number(((request.query || {}) as { limit?: string }).limit || 20)));
    const pattern = `%${q.toLowerCase()}%`;

    const res = await query<FullUserRow>(
      `SELECT u.id::text AS id, u.username, u.email, u.nickname, u.avatar_url, u.banner_url, u.bio,
              u.status_hidden,
              u.last_seen_at, u.created_at,
              us.emoji AS status_emoji, us.text AS status_text, us.is_busy AS status_is_busy, us.expires_at AS status_expires_at,
              np.track AS np_track, np.is_playing AS np_is_playing, np.position_ms AS np_position_ms,
              np.visibility AS np_visibility, np.incognito AS np_incognito, np.updated_at AS np_updated_at,
              EXISTS(SELECT 1 FROM follows f WHERE f.follower_id = $1 AND f.followee_id = u.id) AS is_following,
              EXISTS(SELECT 1 FROM follows f WHERE f.follower_id = u.id AND f.followee_id = $1) AS is_followed_by
       FROM users u
       LEFT JOIN user_status us ON us.user_id = u.id
       LEFT JOIN now_playing np ON np.user_id = u.id
       WHERE u.id <> $1
         AND ($2 = '' OR u.username_lower LIKE $3 OR LOWER(u.nickname) LIKE $3)
         AND NOT EXISTS (
           SELECT 1 FROM blocks b
           WHERE (b.blocker_id = $1 AND b.blocked_id = u.id)
              OR (b.blocker_id = u.id AND b.blocked_id = $1)
         )
       ORDER BY (u.username_lower = $2) DESC, u.last_seen_at DESC
       LIMIT $4`,
      [uid, q.toLowerCase(), pattern, limit],
    );
    return reply.send({
      code: 200,
      users: res.rows.map((r) => formatUserProfile(r, uid)),
    });
  });

  app.get('/api/users/:id', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const targetId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(targetId)) {
      return reply.code(400).send({ code: 400, message: '无效的用户 ID' });
    }
    const blocked = await query(
      `SELECT 1 FROM blocks WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1)`,
      [uid, targetId],
    );
    if (blocked.rowCount && blocked.rowCount > 0) {
      return reply.code(403).send({ code: 403, message: '无法查看该用户主页' });
    }
    const row = await fetchUserWithProfile(targetId, uid);
    if (!row) return reply.code(404).send({ code: 404, message: '用户不存在' });
    return reply.send({ code: 200, user: formatUserProfile(row, uid) });
  });
}
