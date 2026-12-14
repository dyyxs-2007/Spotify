import { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { query } from '../db/pool';
import { requireAuth } from '../utils/auth';
import { sanitizeText, TrackPayloadSchema } from '../utils/sanitize';
import { realtimeHub } from '../realtime/hub';

const StatusSchema = z.object({
  emoji: z.string().trim().max(16).default(''),
  text: z.string().trim().max(80).default(''),
  isBusy: z.boolean().default(false),
  clearAfter: z.enum(['never', '30m', '1h', '4h', 'today', 'week']).optional().default('never'),
  hidden: z.boolean().optional(),
});

const StatusVisibilitySchema = z.object({
  hidden: z.boolean(),
});

const NowPlayingSchema = z.object({
  track: TrackPayloadSchema.nullable().optional(),
  isPlaying: z.boolean().default(false),
  positionMs: z.number().int().nonnegative().default(0),
  visibility: z.enum(['public', 'friends', 'private']).optional(),
  incognito: z.boolean().optional(),
});

function computeExpiresAt(clearAfter: string): Date | null {
  const now = new Date();
  switch (clearAfter) {
    case '30m':
      return new Date(now.getTime() + 30 * 60 * 1000);
    case '1h':
      return new Date(now.getTime() + 60 * 60 * 1000);
    case '4h':
      return new Date(now.getTime() + 4 * 60 * 60 * 1000);
    case 'today': {
      const end = new Date(now);
      end.setHours(23, 59, 59, 999);
      return end;
    }
    case 'week':
      return new Date(now.getTime() + 7 * 24 * 60 * 60 * 1000);
    default:
      return null;
  }
}

export async function registerStatusRoutes(app: FastifyInstance): Promise<void> {
  // Set GitHub-style user status
  app.put('/api/status', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = StatusSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '状态格式无效' });
    }
    const uid = request.authUser!.id;
    const emoji = parsed.data.emoji;
    const text = sanitizeText(parsed.data.text);
    const isBusy = parsed.data.isBusy;
    const expiresAt = computeExpiresAt(parsed.data.clearAfter);

    await query(
      `INSERT INTO user_status (user_id, emoji, text, is_busy, expires_at, updated_at)
       VALUES ($1, $2, $3, $4, $5, NOW())
       ON CONFLICT (user_id) DO UPDATE
         SET emoji = EXCLUDED.emoji,
             text = EXCLUDED.text,
             is_busy = EXCLUDED.is_busy,
             expires_at = EXCLUDED.expires_at,
             updated_at = NOW()`,
      [uid, emoji, text, isBusy, expiresAt],
    );

    if (parsed.data.hidden !== undefined) {
      await query(`UPDATE users SET status_hidden = $1, updated_at = NOW() WHERE id = $2`, [parsed.data.hidden, uid]);
    }

    const visRes = await query<{ status_hidden: boolean }>(`SELECT status_hidden FROM users WHERE id = $1`, [uid]);
    const statusHidden = Boolean(visRes.rows[0]?.status_hidden);

    const status =
      emoji || text || isBusy
        ? { emoji, text, isBusy, expiresAt: expiresAt ? expiresAt.toISOString() : null }
        : null;

    const { followerIds } = await realtimeHub.getAudienceUserIds(uid);
    realtimeHub.sendToUsers(followerIds, 'presence.update', {
      userId: uid,
      online: realtimeHub.isUserOnline(uid),
      lastSeenAt: new Date().toISOString(),
      status: statusHidden ? null : status,
    });

    return reply.send({ code: 200, status, statusHidden });
  });

  app.put('/api/status/visibility', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = StatusVisibilitySchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: '参数无效' });
    }
    const uid = request.authUser!.id;
    const hidden = parsed.data.hidden;
    await query(`UPDATE users SET status_hidden = $1, updated_at = NOW() WHERE id = $2`, [hidden, uid]);

    const stRes = await query<{ emoji: string; text: string; is_busy: boolean; expires_at: Date | null }>(
      `SELECT emoji, text, is_busy, expires_at FROM user_status WHERE user_id = $1`,
      [uid],
    );
    const st = stRes.rows[0];
    const activeStatus =
      st && (st.emoji || st.text || st.is_busy) && (!st.expires_at || st.expires_at.getTime() > Date.now())
        ? {
            emoji: st.emoji,
            text: st.text,
            isBusy: st.is_busy,
            expiresAt: st.expires_at ? st.expires_at.toISOString() : null,
          }
        : null;

    const { followerIds } = await realtimeHub.getAudienceUserIds(uid);
    realtimeHub.sendToUsers(followerIds, 'presence.update', {
      userId: uid,
      online: realtimeHub.isUserOnline(uid),
      lastSeenAt: new Date().toISOString(),
      status: hidden ? null : activeStatus,
    });

    return reply.send({ code: 200, statusHidden: hidden, status: activeStatus });
  });

  app.delete('/api/status', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    await query(
      `UPDATE user_status SET emoji = '', text = '', is_busy = FALSE, expires_at = NULL, updated_at = NOW() WHERE user_id = $1`,
      [uid],
    );
    const { followerIds } = await realtimeHub.getAudienceUserIds(uid);
    realtimeHub.sendToUsers(followerIds, 'presence.update', {
      userId: uid,
      online: realtimeHub.isUserOnline(uid),
      lastSeenAt: new Date().toISOString(),
      status: null,
    });
    return reply.send({ code: 200, status: null });
  });

  // Report current playing track / pause / visibility / incognito
  app.put('/api/now-playing', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = NowPlayingSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '播放状态参数无效' });
    }
    const uid = request.authUser!.id;
    const prev = await query<{ visibility: string; incognito: boolean; track: unknown }>(
      `SELECT visibility, incognito, track FROM now_playing WHERE user_id = $1`,
      [uid],
    );
    const visibility = parsed.data.visibility ?? prev.rows[0]?.visibility ?? 'friends';
    const incognito = parsed.data.incognito ?? prev.rows[0]?.incognito ?? false;
    const track = parsed.data.track !== undefined ? parsed.data.track : prev.rows[0]?.track ?? null;
    const isPlaying = track ? parsed.data.isPlaying : false;
    const positionMs = track ? parsed.data.positionMs : 0;

    await query(
      `INSERT INTO now_playing (user_id, track, is_playing, position_ms, visibility, incognito, updated_at)
       VALUES ($1, $2, $3, $4, $5, $6, NOW())
       ON CONFLICT (user_id) DO UPDATE
         SET track = EXCLUDED.track,
             is_playing = EXCLUDED.is_playing,
             position_ms = EXCLUDED.position_ms,
             visibility = EXCLUDED.visibility,
             incognito = EXCLUDED.incognito,
             updated_at = NOW()`,
      [uid, track ? JSON.stringify(track) : null, isPlaying, positionMs, visibility, incognito],
    );
    await query(`UPDATE users SET last_seen_at = NOW() WHERE id = $1`, [uid]);

    const { friendIds, followerIds } = await realtimeHub.getAudienceUserIds(uid);
    const nowPlayingPayload =
      !incognito && track && visibility !== 'private'
        ? { track, isPlaying, positionMs, updatedAt: new Date().toISOString() }
        : null;

    if (visibility === 'public' && !incognito) {
      realtimeHub.sendToUsers(followerIds, 'nowplaying.update', { userId: uid, nowPlaying: nowPlayingPayload });
    } else if (visibility === 'friends' && !incognito) {
      realtimeHub.sendToUsers(friendIds, 'nowplaying.update', { userId: uid, nowPlaying: nowPlayingPayload });
      const friendSet = new Set(friendIds);
      const nonFriends = followerIds.filter((id) => !friendSet.has(id));
      realtimeHub.sendToUsers(nonFriends, 'nowplaying.update', { userId: uid, nowPlaying: null });
    } else {
      realtimeHub.sendToUsers(followerIds, 'nowplaying.update', { userId: uid, nowPlaying: null });
    }

    return reply.send({
      code: 200,
      nowPlaying: track ? { track, isPlaying, positionMs, updatedAt: new Date().toISOString() } : null,
      visibility,
      incognito,
    });
  });
}
