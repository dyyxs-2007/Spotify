import crypto from 'crypto';
import { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { query, withTransaction } from '../db/pool';
import { requireAuth } from '../utils/auth';
import { formatActiveStatus, sanitizeText, TrackPayloadSchema } from '../utils/sanitize';
import { areMutualFriends } from './social';
import { realtimeHub } from '../realtime/hub';
import { apnsService } from '../services/apns';

const OpenDMSchema = z.object({
  peerId: z.union([z.string(), z.number()]).transform((v) => String(v)),
});

const SendMessageSchema = z.object({
  clientMsgId: z.string().trim().min(1).max(64).optional(),
  type: z.enum(['text', 'track', 'room_invite']).default('text'),
  body: z.string().max(2000).default(''),
  payload: z.record(z.unknown()).nullable().optional(),
});

const ReadSchema = z.object({
  lastReadMessageId: z.coerce.number().int().nonnegative(),
});

function makeDMKey(a: string, b: string): string {
  const na = BigInt(a);
  const nb = BigInt(b);
  return na < nb ? `dm:${na}:${nb}` : `dm:${nb}:${na}`;
}

export interface MessageRow {
  id: string;
  conversation_id: string;
  sender_id: string;
  sender_username?: string;
  sender_nickname?: string;
  client_msg_id: string;
  type: string;
  body: string;
  payload: unknown;
  created_at: Date;
  recalled_at?: Date | null;
}

export function formatMessage(row: MessageRow) {
  const recalled = Boolean(row.recalled_at);
  return {
    id: String(row.id),
    conversationId: String(row.conversation_id),
    senderId: String(row.sender_id),
    senderUsername: row.sender_username,
    senderNickname: row.sender_nickname,
    clientMsgId: row.client_msg_id,
    type: recalled ? 'recalled' : row.type,
    body: recalled ? '撤回了一条消息' : row.body,
    payload: recalled ? null : row.payload || null,
    recalled,
    createdAt: new Date(row.created_at).toISOString(),
  };
}

export async function registerDMRoutes(app: FastifyInstance): Promise<void> {
  // List DM conversations with peer info, last message, unread count
  app.get('/api/dm/conversations', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const res = await query<{
      conversation_id: string;
      last_read_message_id: string;
      muted: boolean;
      updated_at: Date;
      peer_id: string;
      peer_username: string;
      peer_nickname: string;
      peer_avatar_url: string | null;
      peer_banner_url: string | null;
      peer_last_seen_at: Date;
      status_hidden: boolean | null;
      status_emoji: string | null;
      status_text: string | null;
      status_is_busy: boolean | null;
      status_expires_at: Date | null;
      peer_last_read_id: string;
      last_msg_id: string | null;
      last_msg_sender_id: string | null;
      last_msg_type: string | null;
      last_msg_body: string | null;
      last_msg_payload: unknown;
      last_msg_recalled_at: Date | null;
      last_msg_created_at: Date | null;
      unread_count: string;
    }>(
      `SELECT c.id::text AS conversation_id,
              me.last_read_message_id::text AS last_read_message_id,
              me.muted,
              c.updated_at,
              u.id::text AS peer_id,
              u.username AS peer_username,
              u.nickname AS peer_nickname,
              u.avatar_url AS peer_avatar_url,
              u.banner_url AS peer_banner_url,
              u.last_seen_at AS peer_last_seen_at,
              u.status_hidden AS status_hidden,
              us.emoji AS status_emoji,
              us.text AS status_text,
              us.is_busy AS status_is_busy,
              us.expires_at AS status_expires_at,
              peer.last_read_message_id::text AS peer_last_read_id,
              lm.id::text AS last_msg_id,
              lm.sender_id::text AS last_msg_sender_id,
              lm.type AS last_msg_type,
              lm.body AS last_msg_body,
              lm.payload AS last_msg_payload,
              lm.recalled_at AS last_msg_recalled_at,
              lm.created_at AS last_msg_created_at,
              (SELECT COUNT(*) FROM messages m
               WHERE m.conversation_id = c.id
                 AND m.id > me.last_read_message_id
                 AND m.sender_id <> $1
                 AND m.recalled_at IS NULL)::text AS unread_count
       FROM conversation_members me
       JOIN conversations c ON c.id = me.conversation_id AND c.type = 'dm'
       JOIN conversation_members peer ON peer.conversation_id = c.id AND peer.user_id <> $1
       JOIN users u ON u.id = peer.user_id
       LEFT JOIN user_status us ON us.user_id = u.id
       LEFT JOIN messages lm ON lm.id = c.last_message_id
       WHERE me.user_id = $1
         AND NOT EXISTS (
           SELECT 1 FROM blocks b
           WHERE (b.blocker_id = $1 AND b.blocked_id = u.id) OR (b.blocker_id = u.id AND b.blocked_id = $1)
         )
       ORDER BY COALESCE(lm.created_at, c.updated_at) DESC`,
      [uid],
    );

    let totalUnread = 0;
    const conversations = res.rows.map((r) => {
      const unreadCount = Number(r.unread_count || 0);
      totalUnread += unreadCount;
      return {
        id: r.conversation_id,
        type: 'dm',
        muted: r.muted,
        lastReadMessageId: r.last_read_message_id,
        peerLastReadMessageId: r.peer_last_read_id,
        unreadCount,
        updatedAt: new Date(r.updated_at).toISOString(),
        peer: {
          id: r.peer_id,
          username: r.peer_username,
          nickname: r.peer_nickname,
          avatarUrl: r.peer_avatar_url,
          bannerUrl: r.peer_banner_url,
          online: realtimeHub.isUserOnline(r.peer_id),
          lastSeenAt: r.peer_last_seen_at ? new Date(r.peer_last_seen_at).toISOString() : null,
          status: formatActiveStatus(r, false),
        },
        lastMessage: r.last_msg_id
          ? {
              id: r.last_msg_id,
              conversationId: r.conversation_id,
              senderId: r.last_msg_sender_id,
              type: r.last_msg_recalled_at ? 'recalled' : r.last_msg_type,
              body: r.last_msg_recalled_at ? '撤回了一条消息' : r.last_msg_body,
              payload: r.last_msg_recalled_at ? null : r.last_msg_payload || null,
              recalled: Boolean(r.last_msg_recalled_at),
              createdAt: r.last_msg_created_at ? new Date(r.last_msg_created_at).toISOString() : null,
            }
          : null,
      };
    });

    return reply.send({ code: 200, conversations, totalUnread });
  });

  // Get or create DM conversation with a mutual-follow friend
  app.post('/api/dm/conversations', { preHandler: requireAuth }, async (request, reply) => {
    const parsed = OpenDMSchema.safeParse(request.body);
    if (!parsed.success || !/^\d+$/.test(parsed.data.peerId)) {
      return reply.code(400).send({ code: 400, message: '无效的好友 ID' });
    }
    const uid = request.authUser!.id;
    const peerId = parsed.data.peerId;
    if (!(await areMutualFriends(uid, peerId))) {
      return reply.code(403).send({ code: 403, message: '仅互相关注的好友之间可以私聊' });
    }

    const dmKey = makeDMKey(uid, peerId);
    const convId = await withTransaction(async (client) => {
      const ins = await client.query<{ id: string }>(
        `INSERT INTO conversations (type, dm_key) VALUES ('dm', $1)
         ON CONFLICT (dm_key) DO NOTHING
         RETURNING id::text AS id`,
        [dmKey],
      );
      let id = ins.rows[0]?.id;
      if (!id) {
        const existing = await client.query<{ id: string }>(
          `SELECT id::text AS id FROM conversations WHERE dm_key = $1`,
          [dmKey],
        );
        id = existing.rows[0].id;
      }
      await client.query(
        `INSERT INTO conversation_members (conversation_id, user_id) VALUES ($1, $2), ($1, $3) ON CONFLICT DO NOTHING`,
        [id, uid, peerId],
      );
      return id;
    });

    const peerRes = await query<{
      id: string;
      username: string;
      nickname: string;
      avatar_url: string | null;
      banner_url: string | null;
      last_seen_at: Date;
      status_hidden: boolean | null;
      status_emoji: string | null;
      status_text: string | null;
      status_is_busy: boolean | null;
      status_expires_at: Date | null;
      peer_last_read_id: string | null;
    }>(
      `SELECT u.id::text AS id, u.username, u.nickname, u.avatar_url, u.banner_url, u.last_seen_at,
              u.status_hidden,
              us.emoji AS status_emoji, us.text AS status_text, us.is_busy AS status_is_busy, us.expires_at AS status_expires_at,
              pm.last_read_message_id::text AS peer_last_read_id
       FROM users u
       LEFT JOIN user_status us ON us.user_id = u.id
       LEFT JOIN conversation_members pm ON pm.conversation_id = $2 AND pm.user_id = u.id
       WHERE u.id = $1`,
      [peerId, convId],
    );
    const p = peerRes.rows[0];

    return reply.send({
      code: 200,
      conversation: {
        id: convId,
        type: 'dm',
        peerLastReadMessageId: p?.peer_last_read_id || '0',
        peer: p
          ? {
              id: p.id,
              username: p.username,
              nickname: p.nickname,
              avatarUrl: p.avatar_url,
              bannerUrl: p.banner_url,
              online: realtimeHub.isUserOnline(peerId),
              lastSeenAt: new Date(p.last_seen_at).toISOString(),
              status: formatActiveStatus(p, false),
            }
          : null,
      },
    });
  });

  // Fetch messages: supports both upward paging (beforeId) and offline delta sync (afterId)
  app.get('/api/dm/conversations/:id/messages', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const convId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(convId)) {
      return reply.code(400).send({ code: 400, message: '无效的会话 ID' });
    }
    const member = await query(
      `SELECT 1 FROM conversation_members WHERE conversation_id = $1 AND user_id = $2`,
      [convId, uid],
    );
    if (!member.rowCount) {
      return reply.code(403).send({ code: 403, message: '无权访问该会话' });
    }

    const q = (request.query || {}) as { beforeId?: string; afterId?: string; limit?: string };
    const limit = Math.min(100, Math.max(1, Number(q.limit || 50)));

    let res;
    if (q.afterId && /^\d+$/.test(q.afterId)) {
      res = await query<MessageRow>(
        `SELECT m.id::text AS id, m.conversation_id::text AS conversation_id, m.sender_id::text AS sender_id,
                u.username AS sender_username, u.nickname AS sender_nickname,
                m.client_msg_id, m.type, m.body, m.payload, m.created_at, m.recalled_at
         FROM messages m
         JOIN users u ON u.id = m.sender_id
         WHERE m.conversation_id = $1 AND m.id > $2
         ORDER BY m.id ASC
         LIMIT $3`,
        [convId, q.afterId, limit],
      );
      return reply.send({ code: 200, messages: res.rows.map(formatMessage), hasMore: res.rows.length === limit });
    }

    const beforeId = q.beforeId && /^\d+$/.test(q.beforeId) ? q.beforeId : null;
    res = await query<MessageRow>(
      `SELECT m.id::text AS id, m.conversation_id::text AS conversation_id, m.sender_id::text AS sender_id,
              u.username AS sender_username, u.nickname AS sender_nickname,
              m.client_msg_id, m.type, m.body, m.payload, m.created_at, m.recalled_at
       FROM messages m
       JOIN users u ON u.id = m.sender_id
       WHERE m.conversation_id = $1 AND ($2::bigint IS NULL OR m.id < $2)
       ORDER BY m.id DESC
       LIMIT $3`,
      [convId, beforeId, limit],
    );
    const ordered = res.rows.reverse().map(formatMessage);
    return reply.send({ code: 200, messages: ordered, hasMore: res.rows.length === limit });
  });

  // Send message (idempotent on clientMsgId)
  app.post('/api/dm/conversations/:id/messages', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const convId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(convId)) {
      return reply.code(400).send({ code: 400, message: '无效的会话 ID' });
    }
    const parsed = SendMessageSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ code: 400, message: parsed.error.issues[0]?.message || '消息内容无效' });
    }

    const membersRes = await query<{ user_id: string }>(
      `SELECT user_id::text AS user_id FROM conversation_members WHERE conversation_id = $1`,
      [convId],
    );
    const memberIds = membersRes.rows.map((r) => r.user_id);
    if (!memberIds.includes(uid)) {
      return reply.code(403).send({ code: 403, message: '你不在该会话中' });
    }
    const peerId = memberIds.find((id) => id !== uid);
    if (!peerId || !(await areMutualFriends(uid, peerId))) {
      return reply.code(403).send({ code: 403, message: '仅互相关注的好友之间可以发送私聊消息' });
    }

    const clientMsgId = parsed.data.clientMsgId || crypto.randomUUID();
    const type = parsed.data.type;
    let body = sanitizeText(parsed.data.body || '');
    let payload = parsed.data.payload || null;

    if (type === 'text' && !body) {
      return reply.code(400).send({ code: 400, message: '消息内容不能为空' });
    }
    if (type === 'track') {
      const tp = TrackPayloadSchema.safeParse(payload);
      if (!tp.success) {
        return reply.code(400).send({ code: 400, message: '歌曲卡片参数无效' });
      }
      payload = tp.data;
      if (!body) body = `分享歌曲：${tp.data.name}`;
    } else if (type === 'room_invite' && !body) {
      body = '邀请你一起听歌';
    }

    const { message, inserted } = await withTransaction(async (client) => {
      const existing = await client.query<MessageRow>(
        `SELECT m.id::text AS id, m.conversation_id::text AS conversation_id, m.sender_id::text AS sender_id,
                u.username AS sender_username, u.nickname AS sender_nickname,
                m.client_msg_id, m.type, m.body, m.payload, m.created_at, m.recalled_at
         FROM messages m JOIN users u ON u.id = m.sender_id
         WHERE m.sender_id = $1 AND m.client_msg_id = $2`,
        [uid, clientMsgId],
      );
      if (existing.rows[0]) {
        return { message: formatMessage(existing.rows[0]), inserted: false };
      }

      const ins = await client.query<MessageRow>(
        `WITH inserted AS (
           INSERT INTO messages (conversation_id, sender_id, client_msg_id, type, body, payload)
           VALUES ($1, $2, $3, $4, $5, $6)
           RETURNING *
         )
         SELECT inserted.id::text AS id, inserted.conversation_id::text AS conversation_id,
                inserted.sender_id::text AS sender_id, u.username AS sender_username, u.nickname AS sender_nickname,
                inserted.client_msg_id, inserted.type, inserted.body, inserted.payload, inserted.created_at
         FROM inserted JOIN users u ON u.id = inserted.sender_id`,
        [convId, uid, clientMsgId, type, body, payload ? JSON.stringify(payload) : null],
      );
      const msg = ins.rows[0];
      await client.query(`UPDATE conversations SET last_message_id = $1, updated_at = NOW() WHERE id = $2`, [
        msg.id,
        convId,
      ]);
      await client.query(
        `UPDATE conversation_members SET last_read_message_id = GREATEST(last_read_message_id, $1)
         WHERE conversation_id = $2 AND user_id = $3`,
        [msg.id, convId, uid],
      );
      return { message: formatMessage(msg), inserted: true };
    });

    if (inserted) {
      realtimeHub.sendToUsers(memberIds, 'dm.message', message);
      if (peerId) {
        const preview = type === 'track' ? `分享了一首歌：${body}` : type === 'room_invite' ? '邀请你一起听歌' : body;
        void apnsService.sendToUser(peerId, {
          title: message.senderNickname || message.senderUsername || '新私聊消息',
          body: preview.slice(0, 120),
          data: { type: 'dm', conversationId: convId, senderId: uid },
        });
      }
    }

    return reply.code(inserted ? 201 : 200).send({ code: 200, message, duplicate: !inserted });
  });

  // F9: Recall a sent message within 2 minutes
  app.delete('/api/dm/messages/:id', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const msgId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(msgId)) {
      return reply.code(400).send({ code: 400, message: '无效的消息 ID' });
    }
    const existing = await query<{
      id: string;
      conversation_id: string;
      conversation_type: string;
      sender_id: string;
      created_at: Date;
      recalled_at: Date | null;
    }>(
      `SELECT m.id::text AS id, m.conversation_id::text AS conversation_id, c.type AS conversation_type,
              m.sender_id::text AS sender_id, m.created_at, m.recalled_at
       FROM messages m
       JOIN conversations c ON c.id = m.conversation_id
       WHERE m.id = $1`,
      [msgId],
    );
    const row = existing.rows[0];
    if (!row) {
      return reply.code(404).send({ code: 404, message: '消息不存在' });
    }
    if (row.conversation_type !== 'dm') {
      return reply.code(400).send({ code: 400, message: '房间消息不支持撤回' });
    }
    if (row.sender_id !== uid) {
      return reply.code(403).send({ code: 403, message: '只能撤回自己发送的消息' });
    }
    if (Date.now() - new Date(row.created_at).getTime() > 120 * 1000) {
      return reply.code(400).send({ code: 400, message: '超过 2 分钟的消息无法撤回' });
    }
    await query(
      `UPDATE messages SET recalled_at = NOW(), body = '撤回了一条消息', payload = NULL WHERE id = $1`,
      [msgId],
    );
    const membersRes = await query<{ user_id: string }>(
      `SELECT user_id::text AS user_id FROM conversation_members WHERE conversation_id = $1`,
      [row.conversation_id],
    );
    realtimeHub.sendToUsers(
      membersRes.rows.map((r) => r.user_id),
      'dm.recall',
      { conversationId: row.conversation_id, messageId: msgId, userId: uid },
    );
    return reply.send({ code: 200, recalled: true, messageId: msgId });
  });

  // Mark conversation read
  app.post('/api/dm/conversations/:id/read', { preHandler: requireAuth }, async (request, reply) => {
    const uid = request.authUser!.id;
    const convId = String((request.params as { id: string }).id || '');
    if (!/^\d+$/.test(convId)) {
      return reply.code(400).send({ code: 400, message: '无效的会话 ID' });
    }
    const parsed = ReadSchema.safeParse(request.body);
    if (!parsed.success || Number.isNaN(parsed.data.lastReadMessageId)) {
      return reply.code(400).send({ code: 400, message: '无效的已读消息 ID' });
    }

    const updated = await query<{ last_read_message_id: string }>(
      `UPDATE conversation_members
       SET last_read_message_id = GREATEST(last_read_message_id, $1)
       WHERE conversation_id = $2 AND user_id = $3
       RETURNING last_read_message_id::text AS last_read_message_id`,
      [parsed.data.lastReadMessageId, convId, uid],
    );
    if (!updated.rowCount) {
      return reply.code(403).send({ code: 403, message: '无权操作该会话' });
    }

    const peers = await query<{ user_id: string }>(
      `SELECT user_id::text AS user_id FROM conversation_members WHERE conversation_id = $1 AND user_id <> $2`,
      [convId, uid],
    );
    realtimeHub.sendToUsers(
      peers.rows.map((r) => r.user_id),
      'dm.read',
      {
        conversationId: convId,
        userId: uid,
        lastReadMessageId: updated.rows[0].last_read_message_id,
      },
    );

    return reply.send({ code: 200, lastReadMessageId: updated.rows[0].last_read_message_id });
  });
}
