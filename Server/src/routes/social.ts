import { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { query, withTransaction } from '../db/pool';
import { requireAuth } from '../utils/auth';
import { formatVisibleNowPlaying, TrackPayload } from '../utils/sanitize';
import { formatUserProfile } from './auth';
import { realtimeHub } from '../realtime/hub';
import { apnsService } from '../services/apns';

const DeviceTokenSchema = z.object({
  token: z.string().trim().min(16).max(512),
  platform: z.enum(['ios', 'android']).optional().default('ios'),
  environment: z.enum(['production', 'sandbox']).optional().default('production'),
});

interface SnapshotTrack {
  identifier?: string;
  id?: string;
  name?: string;
  artistNames?: string;
  albumName?: string;
  artists?: Array<{ name?: string; identifier?: string }>;
  album?: { name?: string; coverURL?: string; identifier?: string };
  trackCoverURL?: string;
  coverURL?: string;
  duration?: number;
}

function normalizeSnapshotTrack(t: SnapshotTrack): TrackPayload | null {
  const id = String(t.id || t.identifier || '').trim();
  const name = String(t.name || '').trim();
  if (!id || !name) return null;
  let artistNames = '';
  if (typeof t.artistNames === 'string' && t.artistNames.trim()) {
    artistNames = t.artistNames.trim();
  } else if (Array.isArray(t.artists)) {
    artistNames = t.artists
      .map((a) => String(a?.name || '').trim())
      .filter(Boolean)
      .join(' / ');
  }
  const albumName =
    typeof t.albumName === 'string' && t.albumName.trim() ? t.albumName.trim() : String(t.album?.name || '');
  const coverURL = String(t.coverURL || t.trackCoverURL || t.album?.coverURL || '');
  const duration = typeof t.duration === 'number' && Number.isFinite(t.duration) && t.duration >= 0 ? t.duration : 0;
  return { id, name, artistNames, albumName, coverURL, duration };
}

function extractUserMusicTaste(snapshot: unknown, nowPlayingTrack: unknown): {
  tracks: SnapshotTrack[];
  trackIds: Set<string>;
  artistNames: Set<string>;
} {
  const tracks: SnapshotTrack[] = [];
  const trackIds = new Set<string>();
  const artistNames = new Set<string>();
  const addTrack = (raw: unknown) => {
    if (!raw || typeof raw !== 'object') return;
    const t = raw as SnapshotTrack;
    const id = String(t.identifier || t.id || '');
    if (id && !trackIds.has(id)) {
      trackIds.add(id);
      tracks.push(t);
    }
    if (Array.isArray(t.artists)) {
      for (const a of t.artists) {
        const nm = String(a?.name || '').trim();
        if (nm) artistNames.add(nm);
      }
    } else if (typeof t.artistNames === 'string' && t.artistNames.trim()) {
      for (const part of t.artistNames.split(/\s*[/,、]\s*/)) {
        const nm = part.trim();
        if (nm) artistNames.add(nm);
      }
    }
  };
  if (snapshot && typeof snapshot === 'object') {
    const obj = snapshot as Record<string, unknown>;
    if (Array.isArray(obj.likedTracks)) obj.likedTracks.forEach(addTrack);
    if (Array.isArray(obj.userPlaylists)) {
      for (const pl of obj.userPlaylists) {
        if (pl && typeof pl === 'object' && Array.isArray((pl as Record<string, unknown>).tracks)) {
          ((pl as Record<string, unknown>).tracks as unknown[]).forEach(addTrack);
        }
      }
    }
    if (Array.isArray(obj.followedArtists)) {
      for (const a of obj.followedArtists) {
        if (a && typeof a === 'object') {
          const nm = String((a as Record<string, unknown>).name || '').trim();
          if (nm) artistNames.add(nm);
        }
      }
    }
  }
  addTrack(nowPlayingTrack);
  return { tracks, trackIds, artistNames };
}

function deterministicHash(seed: string): number {
  let h = 2166136261;
  for (let i = 0; i < seed.length; i++) {
    h ^= seed.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

async function isBlockedBetween(a: string, b: string): Promise<boolean> {
  const res = await query(
    `SELECT 1 FROM blocks WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1)`,
    [a, b],
  );
  return Boolean(res.rowCount && res.rowCount > 0);
}

export async function areMutualFriends(a: string, b: string): Promise<boolean> {
  if (String(a) === String(b)) return false;
  const res = await query<{ ok: boolean }>(
    `SELECT (
       EXISTS(SELECT 1 FROM follows WHERE follower_id = $1 AND followee_id = $2)
       AND EXISTS(SELECT 1 FROM follows WHERE follower_id = $2 AND followee_id = $1)
       AND NOT EXISTS(SELECT 1 FROM blocks WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1))
     ) AS ok`,
    [a, b],
  );
  return Boolean(res.rows[0]?.ok);
}

const USER_PROFILE_SELECT = `
  SELECT u.id::text AS id, u.username, u.email, u.nickname, u.avatar_url, u.banner_url, u.bio,
         u.status_hidden, u.last_seen_at, u.created_at,
         us.emoji AS status_emoji, us.text AS status_text, us.is_busy AS status_is_busy, us.expires_at AS status_expires_at,
         np.track AS np_track, np.is_playing AS np_is_playing, np.position_ms AS np_position_ms,
         np.visibility AS np_visibility, np.incognito AS np_incognito, np.updated_at AS np_updated_at,
         EXISTS(SELECT 1 FROM follows ff1 WHERE ff1.follower_id = $1 AND ff1.followee_id = u.id) AS is_following,
         EXISTS(SELECT 1 FROM follows ff2 WHERE ff2.follower_id = u.id AND ff2.followee_id = $1) AS is_followed_by,
         (SELECT r.id::text FROM room_members rm JOIN rooms r ON r.id = rm.room_id
          WHERE rm.user_id = u.id AND rm.left_at IS NULL AND r.closed_at IS NULL
          ORDER BY rm.joined_at DESC LIMIT 1) AS active_room_id,
         (SELECT r.name FROM room_members rm JOIN rooms r ON r.id = rm.room_id
          WHERE rm.user_id = u.id AND rm.left_at IS NULL AND r.closed_at IS NULL
          ORDER BY rm.joined_at DESC LIMIT 1) AS active_room_name
`;

export async function registerSocialRoutes(app: FastifyInstance): Promise<void> {
  // Follow user; if mutual -> automatically become friends!
  app.post('/api/social/follow/:userId', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const targetId = String((request.params as { userId: string }).userId || '');
    if (!/^\d+$/.test(targetId) || targetId === uid) {
      return reply.code(400).send({ code: 400, message: '不能关注自己或无效用户' });
    }
    if (await isBlockedBetween(uid, targetId)) {
      return reply.code(403).send({ code: 403, message: '双方存在拉黑关系，无法关注' });
    }
    const exists = await query(`SELECT id FROM users WHERE id = $1`, [targetId]);
    if (!exists.rowCount) {
      return reply.code(404).send({ code: 404, message: '目标用户不存在' });
    }

    await query(
      `INSERT INTO follows (follower_id, followee_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`,
      [uid, targetId],
    );
    const mutual = await areMutualFriends(uid, targetId);

    const meRes = await query<{ nickname: string; username: string }>(
      `SELECT nickname, username FROM users WHERE id = $1`,
      [uid],
    );
    realtimeHub.sendToUser(targetId, 'social.follow', {
      followerId: uid,
      followerUsername: meRes.rows[0]?.username,
      followerNickname: meRes.rows[0]?.nickname,
      becameFriends: mutual,
    });
    const followerName = meRes.rows[0]?.nickname || meRes.rows[0]?.username || '好友';
    void apnsService.sendToUser(targetId, {
      title: mutual ? '新互关好友' : '新粉丝',
      body: mutual ? `你和 ${followerName} 已互相关注成为好友` : `${followerName} 关注了你`,
      data: { type: 'profile', userId: uid },
    });

    return reply.send({
      code: 200,
      isFollowing: true,
      isFriend: mutual,
      message: mutual ? '已互相关注，成为好友' : '关注成功',
    });
  });

  // Unfollow user (automatically ends friendship if previously mutual)
  app.delete('/api/social/follow/:userId', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const targetId = String((request.params as { userId: string }).userId || '');
    if (!/^\d+$/.test(targetId)) {
      return reply.code(400).send({ code: 400, message: '无效的用户 ID' });
    }
    await query(`DELETE FROM follows WHERE follower_id = $1 AND followee_id = $2`, [uid, targetId]);
    realtimeHub.sendToUser(targetId, 'social.unfollow', { followerId: uid });
    return reply.send({ code: 200, isFollowing: false, isFriend: false, message: '已取消关注' });
  });

  // Remove mutual friend cleanly (clears both directions of follow WITHOUT blocking)
  app.delete('/api/social/friends/:userId', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const targetId = String((request.params as { userId: string }).userId || '');
    if (!/^\d+$/.test(targetId) || targetId === uid) {
      return reply.code(400).send({ code: 400, message: '无效的用户 ID' });
    }
    await query(
      `DELETE FROM follows
       WHERE (follower_id = $1 AND followee_id = $2) OR (follower_id = $2 AND followee_id = $1)`,
      [uid, targetId],
    );
    realtimeHub.sendToUser(targetId, 'social.unfollow', { followerId: uid, removedFriend: true });
    return reply.send({
      code: 200,
      isFollowing: false,
      isFollowedBy: false,
      isFriend: false,
      message: '已删除好友',
    });
  });

  // Mutual-follow Friends list
  app.get('/api/social/friends', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const res = await query(
      `${USER_PROFILE_SELECT}
       FROM follows f1
       JOIN follows f2 ON f1.followee_id = f2.follower_id AND f1.follower_id = f2.followee_id
       JOIN users u ON u.id = f1.followee_id
       LEFT JOIN user_status us ON us.user_id = u.id
       LEFT JOIN now_playing np ON np.user_id = u.id
       WHERE f1.follower_id = $1
         AND NOT EXISTS (
           SELECT 1 FROM blocks b
           WHERE (b.blocker_id = $1 AND b.blocked_id = u.id) OR (b.blocker_id = u.id AND b.blocked_id = $1)
         )
       ORDER BY COALESCE(np.is_playing, FALSE) DESC, u.last_seen_at DESC`,
      [uid],
    );
    const friends = res.rows.map((r) => formatUserProfile(r as never, uid));
    friends.sort((a, b) => Number(b.online) - Number(a.online) || Number(Boolean(b.nowPlaying?.isPlaying)) - Number(Boolean(a.nowPlaying?.isPlaying)));
    return reply.send({ code: 200, friends });
  });

  // Following list
  app.get('/api/social/following', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const res = await query(
      `${USER_PROFILE_SELECT}
       FROM follows f
       JOIN users u ON u.id = f.followee_id
       LEFT JOIN user_status us ON us.user_id = u.id
       LEFT JOIN now_playing np ON np.user_id = u.id
       WHERE f.follower_id = $1
       ORDER BY f.created_at DESC`,
      [uid],
    );
    return reply.send({ code: 200, users: res.rows.map((r) => formatUserProfile(r as never, uid)) });
  });

  // Followers list
  app.get('/api/social/followers', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const res = await query(
      `${USER_PROFILE_SELECT}
       FROM follows f
       JOIN users u ON u.id = f.follower_id
       LEFT JOIN user_status us ON us.user_id = u.id
       LEFT JOIN now_playing np ON np.user_id = u.id
       WHERE f.followee_id = $1
       ORDER BY f.created_at DESC`,
      [uid],
    );
    return reply.send({ code: 200, users: res.rows.map((r) => formatUserProfile(r as never, uid)) });
  });

  // Spotify Friend Activity feed (friends + followed users sorted by currently playing / online / recent)
  app.get('/api/social/activity', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const res = await query(
      `${USER_PROFILE_SELECT}
       FROM follows f
       JOIN users u ON u.id = f.followee_id
       LEFT JOIN user_status us ON us.user_id = u.id
       LEFT JOIN now_playing np ON np.user_id = u.id
       WHERE f.follower_id = $1
         AND NOT EXISTS (
           SELECT 1 FROM blocks b
           WHERE (b.blocker_id = $1 AND b.blocked_id = u.id) OR (b.blocker_id = u.id AND b.blocked_id = $1)
         )
       ORDER BY COALESCE(np.updated_at, u.last_seen_at) DESC
       LIMIT 60`,
      [uid],
    );
    const items = res.rows.map((r) => formatUserProfile(r as never, uid));
    items.sort((a, b) => {
      const aScore = (a.activeRoomId ? 8 : 0) + (a.nowPlaying?.isPlaying ? 4 : 0) + (a.online ? 2 : 0) + (a.isFriend ? 1 : 0);
      const bScore = (b.activeRoomId ? 8 : 0) + (b.nowPlaying?.isPlaying ? 4 : 0) + (b.online ? 2 : 0) + (b.isFriend ? 1 : 0);
      return bScore - aScore;
    });
    return reply.send({ code: 200, activity: items });
  });

  // Block user (clears bidirectional follows)
  app.post('/api/social/block/:userId', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const targetId = String((request.params as { userId: string }).userId || '');
    if (!/^\d+$/.test(targetId) || targetId === uid) {
      return reply.code(400).send({ code: 400, message: '无效的目标用户' });
    }
    await withTransaction(async (client) => {
      await client.query(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, [
        uid,
        targetId,
      ]);
      await client.query(
        `DELETE FROM follows WHERE (follower_id = $1 AND followee_id = $2) OR (follower_id = $2 AND followee_id = $1)`,
        [uid, targetId],
      );
    });
    return reply.send({ code: 200, message: '已拉黑该用户' });
  });

  app.delete('/api/social/block/:userId', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const targetId = String((request.params as { userId: string }).userId || '');
    if (!/^\d+$/.test(targetId)) {
      return reply.code(400).send({ code: 400, message: '无效的用户 ID' });
    }
    await query(`DELETE FROM blocks WHERE blocker_id = $1 AND blocked_id = $2`, [uid, targetId]);
    return reply.send({ code: 200, message: '已取消拉黑' });
  });

  app.get('/api/social/blocks', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const res = await query<{ id: string; username: string; nickname: string; avatar_url: string | null }>(
      `SELECT u.id::text AS id, u.username, u.nickname, u.avatar_url
       FROM blocks b JOIN users u ON u.id = b.blocked_id
       WHERE b.blocker_id = $1
       ORDER BY b.created_at DESC`,
      [uid],
    );
    return reply.send({
      code: 200,
      users: res.rows.map((r) => ({ id: r.id, username: r.username, nickname: r.nickname, avatarUrl: r.avatar_url })),
    });
  });

  // Register APNs device token for background push notifications
  app.post('/api/devices/token', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = DeviceTokenSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: '无效的设备推送令牌' });
    }
    const uid = request.authUser!.id;
    await query(
      `INSERT INTO device_tokens (user_id, token, platform, environment, updated_at)
       VALUES ($1, $2, $3, $4, NOW())
       ON CONFLICT (user_id, token) DO UPDATE
         SET platform = EXCLUDED.platform, environment = EXCLUDED.environment, updated_at = NOW()`,
      [uid, parsed.data.token, parsed.data.platform, parsed.data.environment],
    );
    return reply.send({ code: 200, registered: true, apnsEnabled: apnsService.isConfigured });
  });

  app.delete('/api/devices/token', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const body = (request.body || {}) as { token?: string };
    if (body.token) {
      await query(`DELETE FROM device_tokens WHERE user_id = $1 AND token = $2`, [uid, body.token]);
    } else {
      await query(`DELETE FROM device_tokens WHERE user_id = $1`, [uid]);
    }
    return reply.send({ code: 200, removed: true });
  });

  // F3: Music Taste Compatibility (Jaccard similarity across artists + tracks)
  app.get('/api/social/users/:userId/compatibility', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const targetId = String((request.params as { userId: string }).userId || '');
    if (!/^\d+$/.test(targetId) || targetId === uid) {
      return reply.code(400).send({ code: 400, message: '无效的用户 ID' });
    }
    if (await isBlockedBetween(uid, targetId)) {
      return reply.code(403).send({ code: 403, message: '无法查看该用户数据' });
    }
    const rows = await query<{
      id: string;
      nickname: string;
      library_snapshot: unknown;
      np_track: TrackPayload | null;
      np_is_playing: boolean | null;
      np_position_ms: number | null;
      np_visibility: string | null;
      np_incognito: boolean | null;
      np_updated_at: Date | null;
      is_following: boolean;
      is_followed_by: boolean;
    }>(
      `SELECT u.id::text AS id, u.nickname, u.library_snapshot,
              np.track AS np_track, np.is_playing AS np_is_playing, np.position_ms AS np_position_ms,
              np.visibility AS np_visibility, np.incognito AS np_incognito, np.updated_at AS np_updated_at,
              EXISTS(SELECT 1 FROM follows f WHERE f.follower_id = $1 AND f.followee_id = u.id) AS is_following,
              EXISTS(SELECT 1 FROM follows f WHERE f.follower_id = u.id AND f.followee_id = $1) AS is_followed_by
       FROM users u
       LEFT JOIN now_playing np ON np.user_id = u.id
       WHERE u.id = $1 OR u.id = $2`,
      [uid, targetId],
    );
    const meRow = rows.rows.find((r) => r.id === uid);
    const peerRow = rows.rows.find((r) => r.id === targetId);
    if (!meRow || !peerRow) {
      return reply.code(404).send({ code: 404, message: '用户不存在' });
    }

    const peerRel =
      peerRow.is_following && peerRow.is_followed_by ? 'friend' : peerRow.is_following ? 'follower' : 'other';
    const visiblePeerNP = formatVisibleNowPlaying(peerRow, peerRel);

    const meTaste = extractUserMusicTaste(meRow.library_snapshot, meRow.np_track);
    const peerTaste = extractUserMusicTaste(peerRow.library_snapshot, visiblePeerNP ? visiblePeerNP.track : null);

    const commonArtists: string[] = [];
    for (const a of meTaste.artistNames) {
      if (peerTaste.artistNames.has(a)) commonArtists.push(a);
    }
    const commonTracks: string[] = [];
    for (const t of meTaste.tracks) {
      const tid = String(t.identifier || t.id || '');
      if (tid && peerTaste.trackIds.has(tid) && t.name) {
        commonTracks.push(t.name);
      }
    }

    const artistUnion = new Set([...meTaste.artistNames, ...peerTaste.artistNames]).size;
    const trackUnion = new Set([...meTaste.trackIds, ...peerTaste.trackIds]).size;
    const artistJaccard = artistUnion > 0 ? commonArtists.length / artistUnion : 0;
    const trackJaccard = trackUnion > 0 ? commonTracks.length / trackUnion : 0;

    let score: number;
    if (artistUnion === 0 && trackUnion === 0) {
      score = 62;
    } else {
      const blended = artistJaccard * 0.65 + trackJaccard * 0.35;
      score = Math.min(99, Math.max(38, Math.round(42 + blended * 57)));
    }

    const summary =
      commonArtists.length > 0
        ? `你们都常听 ${commonArtists.slice(0, 3).join('、')}`
        : commonTracks.length > 0
          ? `你们都收藏了《${commonTracks[0]}》`
          : '品味各有千秋，适合一起探索新歌';

    return reply.send({
      code: 200,
      compatibility: {
        score,
        commonArtists: commonArtists.slice(0, 6),
        commonTracks: commonTracks.slice(0, 6),
        summary,
      },
    });
  });

  // F4: Daily Blend Shared Playlist (deterministic daily interleaved merge)
  app.get('/api/social/users/:userId/blend', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const targetId = String((request.params as { userId: string }).userId || '');
    if (!/^\d+$/.test(targetId) || targetId === uid) {
      return reply.code(400).send({ code: 400, message: '无效的用户 ID' });
    }
    if (await isBlockedBetween(uid, targetId)) {
      return reply.code(403).send({ code: 403, message: '无法查看该用户数据' });
    }
    const rows = await query<{
      id: string;
      nickname: string;
      library_snapshot: unknown;
      np_track: TrackPayload | null;
      np_is_playing: boolean | null;
      np_position_ms: number | null;
      np_visibility: string | null;
      np_incognito: boolean | null;
      np_updated_at: Date | null;
      is_following: boolean;
      is_followed_by: boolean;
    }>(
      `SELECT u.id::text AS id, u.nickname, u.library_snapshot,
              np.track AS np_track, np.is_playing AS np_is_playing, np.position_ms AS np_position_ms,
              np.visibility AS np_visibility, np.incognito AS np_incognito, np.updated_at AS np_updated_at,
              EXISTS(SELECT 1 FROM follows f WHERE f.follower_id = $1 AND f.followee_id = u.id) AS is_following,
              EXISTS(SELECT 1 FROM follows f WHERE f.follower_id = u.id AND f.followee_id = $1) AS is_followed_by
       FROM users u
       LEFT JOIN now_playing np ON np.user_id = u.id
       WHERE u.id = $1 OR u.id = $2`,
      [uid, targetId],
    );
    const meRow = rows.rows.find((r) => r.id === uid);
    const peerRow = rows.rows.find((r) => r.id === targetId);
    if (!meRow || !peerRow) {
      return reply.code(404).send({ code: 404, message: '用户不存在' });
    }

    const peerRel =
      peerRow.is_following && peerRow.is_followed_by ? 'friend' : peerRow.is_following ? 'follower' : 'other';
    const visiblePeerNP = formatVisibleNowPlaying(peerRow, peerRel);

    const meTaste = extractUserMusicTaste(meRow.library_snapshot, meRow.np_track);
    const peerTaste = extractUserMusicTaste(peerRow.library_snapshot, visiblePeerNP ? visiblePeerNP.track : null);

    const dayKey = new Date().toISOString().slice(0, 10);
    const pairKey = BigInt(uid) < BigInt(targetId) ? `${uid}:${targetId}` : `${targetId}:${uid}`;
    const sortByDay = (list: SnapshotTrack[]) =>
      [...list].sort((a, b) => {
        const ha = deterministicHash(`${dayKey}:${pairKey}:${a.identifier || a.id || a.name}`);
        const hb = deterministicHash(`${dayKey}:${pairKey}:${b.identifier || b.id || b.name}`);
        return ha - hb;
      });

    const aList = sortByDay(meTaste.tracks);
    const bList = sortByDay(peerTaste.tracks);
    const seen = new Set<string>();
    const merged: TrackPayload[] = [];
    const maxLen = Math.max(aList.length, bList.length);
    for (let i = 0; i < maxLen && merged.length < 30; i++) {
      for (const item of [aList[i], bList[i]]) {
        if (!item) continue;
        const normalized = normalizeSnapshotTrack(item);
        if (!normalized || seen.has(normalized.id)) continue;
        seen.add(normalized.id);
        merged.push(normalized);
      }
    }

    const commonArtists: string[] = [];
    for (const a of meTaste.artistNames) {
      if (peerTaste.artistNames.has(a)) commonArtists.push(a);
    }
    const artistUnion = new Set([...meTaste.artistNames, ...peerTaste.artistNames]).size;
    const score = artistUnion > 0 ? Math.min(99, Math.max(38, Math.round(42 + (commonArtists.length / artistUnion) * 57))) : 62;

    return reply.send({
      code: 200,
      blend: {
        id: `blend_${pairKey}`,
        title: `${meRow.nickname} × ${peerRow.nickname} 的 Blend`,
        subtitle: `每日自动融合两人口味 · 契合度 ${score}%`,
        compatibilityScore: score,
        updatedDate: dayKey,
        tracks: merged,
      },
    });
  });
}
