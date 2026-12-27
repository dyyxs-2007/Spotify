import crypto from 'crypto';
import { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { query, withTransaction } from '../db/pool';
import { requireAuth } from '../utils/auth';
import { sanitizeText, TrackPayload, TrackPayloadSchema } from '../utils/sanitize';
import { areMutualFriends } from './social';
import { formatMessage, MessageRow } from './dm';
import { realtimeHub } from '../realtime/hub';

const CreateRoomSchema = z.object({
  name: z.string().trim().min(1, '请输入房间名').max(64),
  privacy: z.enum(['public', 'friends', 'invite']).default('friends'),
  controlMode: z.enum(['host_only', 'everyone']).default('host_only'),
  initialTrack: TrackPayloadSchema.nullable().optional(),
});

const JoinRoomSchema = z.object({
  roomId: z.union([z.string(), z.number()]).transform((v) => String(v)).optional(),
  inviteCode: z.string().trim().min(4).max(12).optional(),
});

const PlaybackActionSchema = z.object({
  action: z.enum(['play', 'pause', 'seek', 'switch']),
  track: TrackPayloadSchema.nullable().optional(),
  positionMs: z.number().int().nonnegative().default(0),
  expectedVersion: z.number().int().positive().optional(),
});

const AddQueueSchema = z.object({
  track: TrackPayloadSchema,
});

const RoomChatSchema = z.object({
  clientMsgId: z.string().trim().min(1).max(64).optional(),
  type: z.enum(['text', 'track']).default('text'),
  body: z.string().max(1000).default(''),
  payload: z.record(z.unknown()).nullable().optional(),
});

const SWITCH_PREBUFFER_LEAD_MS = 1500;

function generateInviteCode(): string {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const bytes = crypto.randomBytes(6);
  let out = '';
  for (let i = 0; i < 6; i++) {
    out += alphabet[bytes[i] % alphabet.length];
  }
  return out;
}

interface RoomRow {
  id: string;
  host_id: string;
  conversation_id: string;
  name: string;
  privacy: string;
  control_mode: string;
  invite_code: string;
  current_track: TrackPayload | null;
  started_at_server_ms: string | null;
  paused_position_ms: number;
  is_playing: boolean;
  version: number;
  created_at: Date;
  closed_at: Date | null;
}

async function recordRoomHistoryTrack(roomId: string, track: TrackPayload | null, playedBy: string | null): Promise<void> {
  if (!track || !track.id) return;
  const latest = await query<{ track_id: string | null }>(
    `SELECT track->>'id' AS track_id FROM room_history WHERE room_id = $1 ORDER BY id DESC LIMIT 1`,
    [roomId],
  );
  if (latest.rows[0]?.track_id === track.id) return;
  await query(
    `INSERT INTO room_history (room_id, track, played_by) VALUES ($1, $2, $3)`,
    [roomId, JSON.stringify(track), playedBy],
  );
}

async function fetchFullRoom(roomId: string) {
  const roomRes = await query<RoomRow>(
    `SELECT id::text AS id, host_id::text AS host_id, conversation_id::text AS conversation_id,
            name, privacy, control_mode, invite_code, current_track,
            started_at_server_ms::text AS started_at_server_ms,
            paused_position_ms, is_playing, version, created_at, closed_at
     FROM rooms WHERE id = $1`,
    [roomId],
  );
  const room = roomRes.rows[0];
  if (!room) return null;

  const membersRes = await query<{
    user_id: string;
    role: string;
    joined_at: Date;
    username: string;
    nickname: string;
    avatar_url: string | null;
  }>(
    `SELECT rm.user_id::text AS user_id, rm.role, rm.joined_at, u.username, u.nickname, u.avatar_url
     FROM room_members rm
     JOIN users u ON u.id = rm.user_id
     WHERE rm.room_id = $1 AND rm.left_at IS NULL
     ORDER BY (rm.role = 'host') DESC, rm.joined_at ASC`,
    [roomId],
  );

  const queueRes = await query<{
    id: string;
    position: number;
    track: TrackPayload;
    added_by: string;
    added_by_nickname: string;
  }>(
    `SELECT rq.id::text AS id, rq.position, rq.track, rq.added_by::text AS added_by, u.nickname AS added_by_nickname
     FROM room_queue rq
     JOIN users u ON u.id = rq.added_by
     WHERE rq.room_id = $1
     ORDER BY rq.position ASC, rq.id ASC`,
    [roomId],
  );

  const historyRes = await query<{
    id: string;
    track: TrackPayload;
    played_by: string | null;
    played_by_nickname: string | null;
    played_at: Date;
  }>(
    `SELECT rh.id::text AS id, rh.track, rh.played_by::text AS played_by,
            u.nickname AS played_by_nickname, rh.played_at
     FROM room_history rh
     LEFT JOIN users u ON u.id = rh.played_by
     WHERE rh.room_id = $1
     ORDER BY rh.id DESC
     LIMIT 100`,
    [roomId],
  );

  const nowMs = Date.now();
  const startedAtServerMs = room.started_at_server_ms ? Number(room.started_at_server_ms) : null;
  let effectiveIsPlaying = room.is_playing;
  let effectiveStartedAt = startedAtServerMs;
  let effectivePausedMs = Number(room.paused_position_ms || 0);
  let computedPositionMs =
    effectiveIsPlaying && effectiveStartedAt !== null
      ? Math.max(0, nowMs - effectiveStartedAt)
      : effectivePausedMs;

  // Prevent stale rooms whose song finished long ago from endlessly reporting isPlaying = true
  const trackDurationMs =
    room.current_track && room.current_track.duration && room.current_track.duration > 0
      ? Math.round(room.current_track.duration * 1000)
      : 0;
  if (effectiveIsPlaying && trackDurationMs > 0 && computedPositionMs >= trackDurationMs + 2500) {
    effectiveIsPlaying = false;
    effectiveStartedAt = null;
    effectivePausedMs = trackDurationMs;
    computedPositionMs = trackDurationMs;
    void query(
      `UPDATE rooms SET is_playing = FALSE, paused_position_ms = $1, started_at_server_ms = NULL, updated_at = NOW()
       WHERE id = $2 AND version = $3`,
      [trackDurationMs, room.id, room.version],
    ).catch(() => {});
  }

  return {
    id: room.id,
    hostId: room.host_id,
    conversationId: room.conversation_id,
    name: room.name,
    privacy: room.privacy,
    controlMode: room.control_mode,
    inviteCode: room.invite_code,
    currentTrack: room.current_track || null,
    startedAtServerMs: effectiveStartedAt,
    pausedPositionMs: effectivePausedMs,
    computedPositionMs,
    isPlaying: effectiveIsPlaying,
    version: room.version,
    closed: Boolean(room.closed_at),
    serverTimeMs: nowMs,
    createdAt: new Date(room.created_at).toISOString(),
    members: membersRes.rows.map((m) => ({
      id: m.user_id,
      username: m.username,
      nickname: m.nickname,
      avatarUrl: m.avatar_url,
      role: m.role,
      online: realtimeHub.isUserOnline(m.user_id),
    })),
    queue: queueRes.rows.map((q) => ({
      id: q.id,
      position: q.position,
      track: q.track,
      addedBy: q.added_by,
      addedByNickname: q.added_by_nickname,
    })),
    history: historyRes.rows.map((h) => ({
      id: h.id,
      track: h.track,
      playedBy: h.played_by || '',
      playedByNickname: h.played_by_nickname || '听友',
      playedAt: new Date(h.played_at).toISOString(),
    })),
  };
}

async function leaveOtherActiveRooms(uid: string, keepRoomId?: string): Promise<void> {
  const activeRes = await query<{ room_id: string }>(
    `SELECT rm.room_id::text AS room_id
     FROM room_members rm
     JOIN rooms r ON r.id = rm.room_id
     WHERE rm.user_id = $1 AND rm.left_at IS NULL AND r.closed_at IS NULL`,
    [uid],
  );
  for (const row of activeRes.rows) {
    if (keepRoomId && row.room_id === keepRoomId) continue;
    const oldRoomId = row.room_id;
    const result = await withTransaction(async (client) => {
      await client.query(`UPDATE room_members SET left_at = NOW() WHERE room_id = $1 AND user_id = $2`, [
        oldRoomId,
        uid,
      ]);
      const remain = await client.query<{ user_id: string }>(
        `SELECT user_id::text AS user_id FROM room_members
         WHERE room_id = $1 AND left_at IS NULL
         ORDER BY joined_at ASC`,
        [oldRoomId],
      );
      if (remain.rows.length === 0) {
        await client.query(`UPDATE rooms SET closed_at = NOW(), is_playing = FALSE, updated_at = NOW() WHERE id = $1`, [
          oldRoomId,
        ]);
        return { closed: true, newHostId: null as string | null, remainingIds: [] as string[] };
      }
      const roomRes = await client.query<{ host_id: string }>(`SELECT host_id::text AS host_id FROM rooms WHERE id = $1`, [
        oldRoomId,
      ]);
      let hostId = roomRes.rows[0]?.host_id || remain.rows[0].user_id;
      if (hostId === uid) {
        hostId = remain.rows[0].user_id;
        await client.query(`UPDATE rooms SET host_id = $1, updated_at = NOW() WHERE id = $2`, [hostId, oldRoomId]);
        await client.query(`UPDATE room_members SET role = 'member' WHERE room_id = $1`, [oldRoomId]);
        await client.query(`UPDATE room_members SET role = 'host' WHERE room_id = $1 AND user_id = $2`, [
          oldRoomId,
          hostId,
        ]);
      }
      return { closed: false, newHostId: hostId, remainingIds: remain.rows.map((r) => r.user_id) };
    });
    if (!result.closed && result.remainingIds.length > 0) {
      const full = await fetchFullRoom(oldRoomId);
      realtimeHub.sendToUsers(result.remainingIds, 'room.member', {
        roomId: oldRoomId,
        action: 'left',
        userId: uid,
        hostId: result.newHostId,
        members: full?.members || [],
      });
    }
  }
}

export async function registerRoomRoutes(app: FastifyInstance): Promise<void> {
  // Create a Listen Together room
  app.post('/api/rooms', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = CreateRoomSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '创建房间参数无效' });
    }
    const uid = request.authUser!.id;
    const name = sanitizeText(parsed.data.name);
    const { privacy, controlMode, initialTrack } = parsed.data;
    const inviteCode = generateInviteCode();
    const nowMs = Date.now();

    await leaveOtherActiveRooms(uid);

    const roomId = await withTransaction(async (client) => {
      const convIns = await client.query<{ id: string }>(
        `INSERT INTO conversations (type) VALUES ('room') RETURNING id::text AS id`,
      );
      const convId = convIns.rows[0].id;
      const startedAt = initialTrack ? nowMs + SWITCH_PREBUFFER_LEAD_MS : null;
      const roomIns = await client.query<{ id: string }>(
        `INSERT INTO rooms (host_id, conversation_id, name, privacy, control_mode, invite_code, current_track, started_at_server_ms, is_playing)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
         RETURNING id::text AS id`,
        [uid, convId, name, privacy, controlMode, inviteCode, initialTrack ? JSON.stringify(initialTrack) : null, startedAt, Boolean(initialTrack)],
      );
      const id = roomIns.rows[0].id;
      await client.query(`INSERT INTO room_members (room_id, user_id, role) VALUES ($1, $2, 'host')`, [id, uid]);
      await client.query(`INSERT INTO conversation_members (conversation_id, user_id) VALUES ($1, $2)`, [convId, uid]);
      if (initialTrack) {
        await client.query(
          `INSERT INTO room_history (room_id, track, played_by) VALUES ($1, $2, $3)`,
          [id, JSON.stringify(initialTrack), uid],
        );
      }
      return id;
    });

    const room = await fetchFullRoom(roomId);
    return reply.code(201).send({ code: 200, room });
  });

  // List active rooms visible to user (joined, friends' rooms, or public rooms)
  app.get('/api/rooms', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const res = await query<{ id: string }>(
      `SELECT r.id::text AS id
       FROM rooms r
       WHERE r.closed_at IS NULL
         AND (
           r.privacy = 'public'
           OR EXISTS(SELECT 1 FROM room_members rm WHERE rm.room_id = r.id AND rm.user_id = $1 AND rm.left_at IS NULL)
           OR (
             r.privacy = 'friends'
             AND EXISTS(SELECT 1 FROM follows f1 WHERE f1.follower_id = $1 AND f1.followee_id = r.host_id)
             AND EXISTS(SELECT 1 FROM follows f2 WHERE f2.follower_id = r.host_id AND f2.followee_id = $1)
           )
         )
         AND NOT EXISTS (
           SELECT 1 FROM blocks b
           WHERE (b.blocker_id = $1 AND b.blocked_id = r.host_id) OR (b.blocker_id = r.host_id AND b.blocked_id = $1)
         )
       ORDER BY r.updated_at DESC
       LIMIT 30`,
      [uid],
    );
    const rooms = [];
    for (const row of res.rows) {
      const full = await fetchFullRoom(row.id);
      if (full) rooms.push(full);
    }
    return reply.send({ code: 200, rooms });
  });

  // Get single room details
  app.get('/api/rooms/:id', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const roomId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(roomId)) {
      return reply.code(400).send({ code: 400, message: '无效的房间 ID' });
    }
    const room = await fetchFullRoom(roomId);
    if (!room || room.closed) {
      return reply.code(404).send({ code: 404, message: '房间不存在或已关闭' });
    }
    const blocked = await query(
      `SELECT 1 FROM blocks WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1)`,
      [uid, room.hostId],
    );
    if (blocked.rowCount && blocked.rowCount > 0) {
      return reply.code(403).send({ code: 403, message: '无权访问该房间' });
    }
    const isMember = room.hostId === uid || room.members.some((m) => m.id === uid);
    if (!isMember) {
      if (room.privacy === 'invite') {
        return reply.code(403).send({ code: 403, message: '该房间仅限邀请加入' });
      }
      if (room.privacy === 'friends' && !(await areMutualFriends(uid, room.hostId))) {
        return reply.code(403).send({ code: 403, message: '该房间仅限互关好友查看' });
      }
    }
    return reply.send({ code: 200, room });
  });

  // Join room by roomId or 6-char inviteCode
  app.post('/api/rooms/join', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = JoinRoomSchema.safeParse(request.body);
    if (!parsed.success || (!parsed.data.roomId && !parsed.data.inviteCode)) {
      return reply.code(400).send({ code: 400, message: '请提供房间 ID 或 6 位邀请码' });
    }
    if (parsed.data.roomId && !/^\d+$/.test(parsed.data.roomId)) {
      return reply.code(400).send({ code: 400, message: '无效的房间 ID' });
    }
    const uid = request.authUser!.id;
    const roomRes = parsed.data.inviteCode
      ? await query<RoomRow>(
          `SELECT id::text AS id, host_id::text AS host_id, conversation_id::text AS conversation_id, privacy, closed_at
           FROM rooms WHERE UPPER(invite_code) = UPPER($1)`,
          [parsed.data.inviteCode],
        )
      : await query<RoomRow>(
          `SELECT id::text AS id, host_id::text AS host_id, conversation_id::text AS conversation_id, privacy, closed_at
           FROM rooms WHERE id = $1`,
          [parsed.data.roomId],
        );

    const target = roomRes.rows[0];
    if (!target || target.closed_at) {
      return reply.code(404).send({ code: 404, message: '房间不存在或已关闭' });
    }

    const blocked = await query(
      `SELECT 1 FROM blocks WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1)`,
      [uid, target.host_id],
    );
    if (blocked.rowCount && blocked.rowCount > 0) {
      return reply.code(403).send({ code: 403, message: '无法加入该房间' });
    }

    // Invite-only rooms require an explicit inviteCode unless caller is already host or active member
    if (target.privacy === 'invite' && !parsed.data.inviteCode && target.host_id !== uid) {
      const existingMem = await query(
        `SELECT 1 FROM room_members WHERE room_id = $1 AND user_id = $2 AND left_at IS NULL`,
        [target.id, uid],
      );
      if (!existingMem.rowCount) {
        return reply.code(403).send({ code: 403, message: '该房间仅限通过邀请码加入' });
      }
    }

    // Friends-only rooms require mutual friendship unless joining with explicit inviteCode or already host
    if (target.privacy === 'friends' && !parsed.data.inviteCode && target.host_id !== uid) {
      if (!(await areMutualFriends(uid, target.host_id))) {
        return reply.code(403).send({ code: 403, message: '该房间仅限互关好友加入（或使用邀请码）' });
      }
    }

    await leaveOtherActiveRooms(uid, target.id);

    await withTransaction(async (client) => {
      await client.query(
        `INSERT INTO room_members (room_id, user_id, role, joined_at, left_at)
         VALUES ($1, $2, CASE WHEN $2::bigint = $3::bigint THEN 'host' ELSE 'member' END, NOW(), NULL)
         ON CONFLICT (room_id, user_id) DO UPDATE SET left_at = NULL, joined_at = NOW()`,
        [target.id, uid, target.host_id],
      );
      await client.query(
        `INSERT INTO conversation_members (conversation_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`,
        [target.conversation_id, uid],
      );
    });

    const full = await fetchFullRoom(target.id);
    if (full) {
      const memberIds = full.members.map((m) => m.id);
      realtimeHub.sendToUsers(memberIds, 'room.member', {
        roomId: full.id,
        action: 'joined',
        userId: uid,
        hostId: full.hostId,
        members: full.members,
      });
    }
    return reply.send({ code: 200, room: full });
  });

  // Leave room (transfers host if host leaves; closes room when empty)
  app.post('/api/rooms/:id/leave', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const roomId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(roomId)) {
      return reply.code(400).send({ code: 400, message: '无效的房间 ID' });
    }

    const result = await withTransaction(async (client) => {
      await client.query(`UPDATE room_members SET left_at = NOW() WHERE room_id = $1 AND user_id = $2`, [roomId, uid]);
      const remain = await client.query<{ user_id: string }>(
        `SELECT user_id::text AS user_id FROM room_members
         WHERE room_id = $1 AND left_at IS NULL
         ORDER BY joined_at ASC`,
        [roomId],
      );
      if (remain.rows.length === 0) {
        await client.query(`UPDATE rooms SET closed_at = NOW(), is_playing = FALSE, updated_at = NOW() WHERE id = $1`, [
          roomId,
        ]);
        return { closed: true, newHostId: null as string | null, remainingIds: [] as string[] };
      }
      const roomRes = await client.query<{ host_id: string }>(`SELECT host_id::text AS host_id FROM rooms WHERE id = $1`, [
        roomId,
      ]);
      let hostId = roomRes.rows[0]?.host_id || remain.rows[0].user_id;
      if (hostId === uid) {
        hostId = remain.rows[0].user_id;
        await client.query(`UPDATE rooms SET host_id = $1, updated_at = NOW() WHERE id = $2`, [hostId, roomId]);
        await client.query(`UPDATE room_members SET role = 'member' WHERE room_id = $1`, [roomId]);
        await client.query(`UPDATE room_members SET role = 'host' WHERE room_id = $1 AND user_id = $2`, [
          roomId,
          hostId,
        ]);
      }
      return { closed: false, newHostId: hostId, remainingIds: remain.rows.map((r) => r.user_id) };
    });

    if (result.closed) {
      realtimeHub.sendToUser(uid, 'room.closed', { roomId });
    } else {
      const full = await fetchFullRoom(roomId);
      realtimeHub.sendToUsers(result.remainingIds, 'room.member', {
        roomId,
        action: 'left',
        userId: uid,
        hostId: result.newHostId,
        members: full?.members || [],
      });
    }

    return reply.send({ code: 200, closed: result.closed, newHostId: result.newHostId });
  });

  // Synchronized playback control (play / pause / seek / switch) with optimistic version lock
  app.post('/api/rooms/:id/playback', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const roomId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(roomId)) {
      return reply.code(400).send({ code: 400, message: '无效的房间 ID' });
    }
    const parsed = PlaybackActionSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '播控参数无效' });
    }

    const memberRes = await query<{ role: string }>(
      `SELECT role FROM room_members WHERE room_id = $1 AND user_id = $2 AND left_at IS NULL`,
      [roomId, uid],
    );
    if (!memberRes.rowCount) {
      return reply.code(403).send({ code: 403, message: '请先加入房间' });
    }

    const roomRes = await query<RoomRow>(
      `SELECT id::text AS id, host_id::text AS host_id, control_mode, current_track,
              started_at_server_ms::text AS started_at_server_ms, paused_position_ms, is_playing, version, closed_at
       FROM rooms WHERE id = $1`,
      [roomId],
    );
    const current = roomRes.rows[0];
    if (!current || current.closed_at) {
      return reply.code(404).send({ code: 404, message: '房间已关闭' });
    }
    if (current.control_mode === 'host_only' && current.host_id !== uid) {
      return reply.code(403).send({ code: 403, message: '当前房间仅允许房主控制播放' });
    }
    if (parsed.data.expectedVersion !== undefined && parsed.data.expectedVersion !== current.version) {
      const latest = await fetchFullRoom(roomId);
      return reply.code(409).send({ code: 409, message: '房间播放状态已更新', room: latest });
    }

    const nowMs = Date.now();
    let track = current.current_track;
    let isPlaying = current.is_playing;
    let startedAtServerMs = current.started_at_server_ms ? Number(current.started_at_server_ms) : null;
    let pausedPositionMs = Number(current.paused_position_ms || 0);

    switch (parsed.data.action) {
      case 'switch':
        if (!parsed.data.track) {
          return reply.code(400).send({ code: 400, message: '切歌需要提供 track 信息' });
        }
        track = parsed.data.track;
        isPlaying = true;
        // 1.5s pre-buffer lead window so all listeners load the URL before playback hits 0ms
        startedAtServerMs = nowMs + SWITCH_PREBUFFER_LEAD_MS;
        pausedPositionMs = 0;
        break;
      case 'play':
        if (parsed.data.track) track = parsed.data.track;
        isPlaying = true;
        pausedPositionMs = parsed.data.positionMs;
        startedAtServerMs = nowMs - pausedPositionMs;
        break;
      case 'pause':
        isPlaying = false;
        pausedPositionMs = parsed.data.positionMs;
        startedAtServerMs = null;
        break;
      case 'seek':
        pausedPositionMs = parsed.data.positionMs;
        if (isPlaying) {
          startedAtServerMs = nowMs - pausedPositionMs;
        }
        break;
    }

    const nextVersion = current.version + 1;
    const upd = await query(
      `UPDATE rooms
       SET current_track = $1, started_at_server_ms = $2, paused_position_ms = $3,
           is_playing = $4, version = $5, updated_at = NOW()
       WHERE id = $6 AND version = $7 AND closed_at IS NULL`,
      [
        track ? JSON.stringify(track) : null,
        startedAtServerMs,
        pausedPositionMs,
        isPlaying,
        nextVersion,
        roomId,
        current.version,
      ],
    );
    if (!upd.rowCount) {
      const latest = await fetchFullRoom(roomId);
      return reply.code(409).send({ code: 409, message: '房间播放状态已更新', room: latest });
    }
    if (parsed.data.action === 'switch') {
      await query(`DELETE FROM room_skip_votes WHERE room_id = $1`, [roomId]);
      await recordRoomHistoryTrack(roomId, track, uid);
    } else if (parsed.data.action === 'play' && track) {
      await recordRoomHistoryTrack(roomId, track, uid);
    }

    const full = await fetchFullRoom(roomId);
    if (full) {
      realtimeHub.sendToUsers(
        full.members.map((m) => m.id),
        'room.state',
        {
          roomId: full.id,
          actorId: uid,
          action: parsed.data.action,
          currentTrack: full.currentTrack,
          startedAtServerMs: full.startedAtServerMs,
          pausedPositionMs: full.pausedPositionMs,
          computedPositionMs: full.computedPositionMs,
          isPlaying: full.isPlaying,
          version: full.version,
          serverTimeMs: full.serverTimeMs,
          history: full.history,
        },
      );
    }

    return reply.send({ code: 200, room: full });
  });

  // Add track to shared queue
  app.post('/api/rooms/:id/queue', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const roomId = String((request.params as { id: string }).id || '');
    const parsed = AddQueueSchema.safeParse(request.body);
    if (!/^\d+$/.test(roomId) || !parsed.success) {
      return reply.code(400).send({ code: 400, message: '无效的点歌参数' });
    }
    const member = await query(
      `SELECT 1 FROM room_members WHERE room_id = $1 AND user_id = $2 AND left_at IS NULL`,
      [roomId, uid],
    );
    if (!member.rowCount) {
      return reply.code(403).send({ code: 403, message: '请先加入房间' });
    }

    const posRes = await query<{ next_pos: number }>(
      `SELECT COALESCE(MAX(position), 0) + 1 AS next_pos FROM room_queue WHERE room_id = $1`,
      [roomId],
    );
    await query(
      `INSERT INTO room_queue (room_id, position, track, added_by) VALUES ($1, $2, $3, $4)`,
      [roomId, posRes.rows[0].next_pos, JSON.stringify(parsed.data.track), uid],
    );

    const full = await fetchFullRoom(roomId);
    if (full) {
      realtimeHub.sendToUsers(
        full.members.map((m) => m.id),
        'room.queue',
        { roomId: full.id, queue: full.queue },
      );
    }
    return reply.code(201).send({ code: 200, queue: full?.queue || [] });
  });

  // Remove item from shared queue
  app.delete('/api/rooms/:id/queue/:itemId', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const { id: roomId, itemId } = request.params as { id: string; itemId: string };
    if (!/^\d+$/.test(roomId) || !/^\d+$/.test(itemId)) {
      return reply.code(400).send({ code: 400, message: '参数无效' });
    }
    const member = await query(
      `SELECT 1 FROM room_members WHERE room_id = $1 AND user_id = $2 AND left_at IS NULL`,
      [roomId, uid],
    );
    if (!member.rowCount) {
      return reply.code(403).send({ code: 403, message: '请先加入房间' });
    }
    const roomMeta = await query<{ host_id: string; control_mode: string }>(
      `SELECT host_id::text AS host_id, control_mode FROM rooms WHERE id = $1 AND closed_at IS NULL`,
      [roomId],
    );
    const meta = roomMeta.rows[0];
    if (!meta) {
      return reply.code(404).send({ code: 404, message: '房间不存在或已关闭' });
    }
    if (meta.control_mode === 'host_only' && meta.host_id !== uid) {
      const itemRes = await query<{ added_by: string }>(
        `SELECT added_by::text AS added_by FROM room_queue WHERE id = $1 AND room_id = $2`,
        [itemId, roomId],
      );
      if (itemRes.rows[0] && itemRes.rows[0].added_by !== uid) {
        return reply.code(403).send({ code: 403, message: '当前房间仅房主或点歌人可移出队列' });
      }
    }
    await query(`DELETE FROM room_queue WHERE id = $1 AND room_id = $2`, [itemId, roomId]);
    const full = await fetchFullRoom(roomId);
    if (full) {
      realtimeHub.sendToUsers(
        full.members.map((m) => m.id),
        'room.queue',
        { roomId: full.id, queue: full.queue },
      );
    }
    return reply.send({ code: 200, queue: full?.queue || [] });
  });

  // Room chat messages
  app.get('/api/rooms/:id/messages', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const roomId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(roomId)) {
      return reply.code(400).send({ code: 400, message: '无效的房间 ID' });
    }
    const roomRes = await query<{ conversation_id: string }>(
      `SELECT r.conversation_id::text AS conversation_id
       FROM rooms r JOIN room_members rm ON rm.room_id = r.id
       WHERE r.id = $1 AND rm.user_id = $2 AND rm.left_at IS NULL`,
      [roomId, uid],
    );
    if (!roomRes.rowCount) {
      return reply.code(403).send({ code: 403, message: '请先加入房间' });
    }
    const convId = roomRes.rows[0].conversation_id;
    const res = await query<MessageRow>(
      `SELECT m.id::text AS id, m.conversation_id::text AS conversation_id, m.sender_id::text AS sender_id,
              u.username AS sender_username, u.nickname AS sender_nickname,
              m.client_msg_id, m.type, m.body, m.payload, m.created_at
       FROM messages m JOIN users u ON u.id = m.sender_id
       WHERE m.conversation_id = $1
       ORDER BY m.id DESC
       LIMIT 60`,
      [convId],
    );
    return reply.send({ code: 200, messages: res.rows.reverse().map(formatMessage) });
  });

  app.post('/api/rooms/:id/messages', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const roomId = String((request.params as { id: string }).id || '');
    const parsed = RoomChatSchema.safeParse(request.body);
    if (!/^\d+$/.test(roomId) || !parsed.success) {
      return reply.code(400).send({ code: 400, message: '消息格式无效' });
    }
    const roomRes = await query<{ conversation_id: string }>(
      `SELECT r.conversation_id::text AS conversation_id
       FROM rooms r JOIN room_members rm ON rm.room_id = r.id
       WHERE r.id = $1 AND rm.user_id = $2 AND rm.left_at IS NULL AND r.closed_at IS NULL`,
      [roomId, uid],
    );
    if (!roomRes.rowCount) {
      return reply.code(403).send({ code: 403, message: '你不在该活跃房间中' });
    }
    const convId = roomRes.rows[0].conversation_id;
    const clientMsgId = parsed.data.clientMsgId || crypto.randomUUID();
    const body = sanitizeText(parsed.data.body || '');
    if (parsed.data.type === 'text' && !body) {
      return reply.code(400).send({ code: 400, message: '消息不能为空' });
    }

    const ins = await query<MessageRow>(
      `WITH inserted AS (
         INSERT INTO messages (conversation_id, sender_id, client_msg_id, type, body, payload)
         VALUES ($1, $2, $3, $4, $5, $6)
         ON CONFLICT (sender_id, client_msg_id) DO UPDATE SET body = EXCLUDED.body
         RETURNING *
       )
       SELECT inserted.id::text AS id, inserted.conversation_id::text AS conversation_id,
              inserted.sender_id::text AS sender_id, u.username AS sender_username, u.nickname AS sender_nickname,
              inserted.client_msg_id, inserted.type, inserted.body, inserted.payload, inserted.created_at
       FROM inserted JOIN users u ON u.id = inserted.sender_id`,
      [convId, uid, clientMsgId, parsed.data.type, body, parsed.data.payload ? JSON.stringify(parsed.data.payload) : null],
    );
    const message = { ...formatMessage(ins.rows[0]), roomId };
    const memberIds = await realtimeHub.getActiveRoomMemberIds(roomId);
    realtimeHub.sendToUsers(memberIds, 'room.chat', message);
    return reply.code(201).send({ code: 200, message });
  });

  // F5: Host transfer
  app.post('/api/rooms/:id/transfer-host', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const roomId = String((request.params as { id: string }).id || '');
    const body = (request.body || {}) as { targetUserId?: string | number };
    const targetUserId = String(body.targetUserId || '');
    if (!/^\d+$/.test(roomId) || !/^\d+$/.test(targetUserId) || targetUserId === uid) {
      return reply.code(400).send({ code: 400, message: '参数无效' });
    }
    const roomRes = await query<{ host_id: string }>(`SELECT host_id::text AS host_id FROM rooms WHERE id = $1 AND closed_at IS NULL`, [roomId]);
    if (!roomRes.rows[0] || roomRes.rows[0].host_id !== uid) {
      return reply.code(403).send({ code: 403, message: '仅房主可转让房主权限' });
    }
    const targetMember = await query(
      `SELECT 1 FROM room_members WHERE room_id = $1 AND user_id = $2 AND left_at IS NULL`,
      [roomId, targetUserId],
    );
    if (!targetMember.rowCount) {
      return reply.code(404).send({ code: 404, message: '对方当前不在房间中' });
    }
    await withTransaction(async (client) => {
      await client.query(`UPDATE rooms SET host_id = $1, updated_at = NOW() WHERE id = $2`, [targetUserId, roomId]);
      await client.query(`UPDATE room_members SET role = 'member' WHERE room_id = $1`, [roomId]);
      await client.query(`UPDATE room_members SET role = 'host' WHERE room_id = $1 AND user_id = $2`, [roomId, targetUserId]);
    });
    const full = await fetchFullRoom(roomId);
    if (full) {
      realtimeHub.sendToUsers(
        full.members.map((m) => m.id),
        'room.member',
        {
          roomId: full.id,
          action: 'host_transferred',
          userId: targetUserId,
          hostId: full.hostId,
          members: full.members,
        },
      );
    }
    return reply.send({ code: 200, room: full });
  });

  // F5: Vote-to-skip (majority automatically advances to next queued track)
  app.post('/api/rooms/:id/vote-skip', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const roomId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(roomId)) {
      return reply.code(400).send({ code: 400, message: '无效的房间 ID' });
    }

    const voteOutcome = await withTransaction(async (client) => {
      const rLock = await client.query<RoomRow>(
        `SELECT id::text AS id, current_track, started_at_server_ms::text AS started_at_server_ms,
                paused_position_ms, is_playing, closed_at
         FROM rooms WHERE id = $1 FOR UPDATE`,
        [roomId],
      );
      const lockedRoom = rLock.rows[0];
      if (!lockedRoom || lockedRoom.closed_at) {
        return { errorStatus: 404, errorMsg: '房间不存在或已关闭' as string };
      }
      const membersRes = await client.query<{ user_id: string; username: string; nickname: string }>(
        `SELECT rm.user_id::text AS user_id, u.username, u.nickname
         FROM room_members rm JOIN users u ON u.id = rm.user_id
         WHERE rm.room_id = $1 AND rm.left_at IS NULL`,
        [roomId],
      );
      const voter = membersRes.rows.find((m) => m.user_id === uid);
      if (!voter) {
        return { errorStatus: 403, errorMsg: '请先加入房间' as string };
      }
      const trackId = lockedRoom.current_track?.id || 'none';
      await client.query(
        `INSERT INTO room_skip_votes (room_id, track_id, user_id) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
        [roomId, trackId, uid],
      );
      const votesRes = await client.query<{ cnt: string }>(
        `SELECT COUNT(*)::text AS cnt FROM room_skip_votes WHERE room_id = $1 AND track_id = $2`,
        [roomId, trackId],
      );
      const voteCount = Number(votesRes.rows[0]?.cnt || 0);
      const required = Math.max(1, Math.ceil(membersRes.rows.length / 2));
      const passed = voteCount >= required;

      let switchedNext = false;
      if (passed) {
        await client.query(`DELETE FROM room_skip_votes WHERE room_id = $1`, [roomId]);
        const nextQueueRes = await client.query<{ id: string; track: TrackPayload; added_by: string }>(
          `SELECT id::text AS id, track, added_by::text AS added_by
           FROM room_queue WHERE room_id = $1
           ORDER BY position ASC, id ASC LIMIT 1`,
          [roomId],
        );
        const nextItem = nextQueueRes.rows[0];
        const nowMs = Date.now();
        if (nextItem) {
          switchedNext = true;
          await client.query(`DELETE FROM room_queue WHERE id = $1`, [nextItem.id]);
          await client.query(
            `UPDATE rooms SET current_track = $1, started_at_server_ms = $2, paused_position_ms = 0,
                              is_playing = TRUE, version = version + 1, updated_at = NOW()
             WHERE id = $3`,
            [JSON.stringify(nextItem.track), nowMs + SWITCH_PREBUFFER_LEAD_MS, roomId],
          );
          const latestHist = await client.query<{ track_id: string | null }>(
            `SELECT track->>'id' AS track_id FROM room_history WHERE room_id = $1 ORDER BY id DESC LIMIT 1`,
            [roomId],
          );
          if (nextItem.track?.id && latestHist.rows[0]?.track_id !== nextItem.track.id) {
            await client.query(
              `INSERT INTO room_history (room_id, track, played_by) VALUES ($1, $2, $3)`,
              [roomId, JSON.stringify(nextItem.track), nextItem.added_by || uid],
            );
          }
        } else {
          const trackDurMs =
            lockedRoom.current_track && lockedRoom.current_track.duration && lockedRoom.current_track.duration > 0
              ? Math.round(lockedRoom.current_track.duration * 1000)
              : Math.max(
                  0,
                  lockedRoom.is_playing && lockedRoom.started_at_server_ms
                    ? nowMs - Number(lockedRoom.started_at_server_ms)
                    : Number(lockedRoom.paused_position_ms || 0),
                );
          await client.query(
            `UPDATE rooms SET is_playing = FALSE, started_at_server_ms = NULL, paused_position_ms = $1,
                              version = version + 1, updated_at = NOW()
             WHERE id = $2`,
            [trackDurMs, roomId],
          );
        }
      }
      return {
        errorStatus: 0,
        errorMsg: '',
        trackId,
        voteCount,
        required,
        passed,
        switchedNext,
        voterNickname: voter.nickname || voter.username,
      };
    });

    if (voteOutcome.errorStatus) {
      return reply.code(voteOutcome.errorStatus).send({ code: voteOutcome.errorStatus, message: voteOutcome.errorMsg });
    }

    const updatedRoom = await fetchFullRoom(roomId);
    if (updatedRoom && voteOutcome.passed) {
      realtimeHub.sendToUsers(
        updatedRoom.members.map((m) => m.id),
        'room.state',
        {
          roomId: updatedRoom.id,
          actorId: uid,
          action: voteOutcome.switchedNext ? 'switch' : 'pause',
          currentTrack: updatedRoom.currentTrack,
          startedAtServerMs: updatedRoom.startedAtServerMs,
          pausedPositionMs: updatedRoom.pausedPositionMs,
          computedPositionMs: updatedRoom.computedPositionMs,
          isPlaying: updatedRoom.isPlaying,
          version: updatedRoom.version,
          serverTimeMs: updatedRoom.serverTimeMs,
          history: updatedRoom.history,
        },
      );
      if (voteOutcome.switchedNext) {
        realtimeHub.sendToUsers(
          updatedRoom.members.map((m) => m.id),
          'room.queue',
          { roomId: updatedRoom.id, queue: updatedRoom.queue },
        );
      }
    }

    if (updatedRoom) {
      realtimeHub.sendToUsers(
        updatedRoom.members.map((m) => m.id),
        'room.vote_skip',
        {
          roomId: updatedRoom.id,
          trackId: voteOutcome.trackId,
          count: voteOutcome.voteCount,
          required: voteOutcome.required,
          passed: voteOutcome.passed,
          voterId: uid,
          voterNickname: voteOutcome.voterNickname,
        },
      );
    }

    return reply.send({
      code: 200,
      count: voteOutcome.voteCount,
      required: voteOutcome.required,
      passed: voteOutcome.passed,
      room: updatedRoom,
    });
  });
}
