import { FastifyInstance } from 'fastify';
import { WebSocket } from 'ws';
import { query } from '../db/pool';
import { verifyAccessToken } from '../utils/auth';

export interface RealtimeEnvelope {
  event: string;
  data: unknown;
  serverTimeMs: number;
}

class RealtimeHub {
  private connections = new Map<string, Set<WebSocket>>();

  addConnection(userId: string, ws: WebSocket): boolean {
    let set = this.connections.get(userId);
    const wasOffline = !set || set.size === 0;
    if (!set) {
      set = new Set();
      this.connections.set(userId, set);
    }
    set.add(ws);
    return wasOffline;
  }

  removeConnection(userId: string, ws: WebSocket): boolean {
    const set = this.connections.get(userId);
    if (!set) return false;
    set.delete(ws);
    if (set.size === 0) {
      this.connections.delete(userId);
      return true;
    }
    return false;
  }

  isUserOnline(userId: string): boolean {
    const set = this.connections.get(String(userId));
    return Boolean(set && set.size > 0);
  }

  sendToUser(userId: string, event: string, data: unknown): void {
    const set = this.connections.get(String(userId));
    if (!set || set.size === 0) return;
    const payload: RealtimeEnvelope = {
      event,
      data,
      serverTimeMs: Date.now(),
    };
    const serialized = JSON.stringify(payload);
    for (const ws of set) {
      if (ws.readyState === WebSocket.OPEN) {
        ws.send(serialized);
      }
    }
  }

  sendToUsers(userIds: Iterable<string>, event: string, data: unknown, excludeUserId?: string): void {
    const seen = new Set<string>();
    for (const rawId of userIds) {
      const id = String(rawId);
      if (excludeUserId && id === String(excludeUserId)) continue;
      if (seen.has(id)) continue;
      seen.add(id);
      this.sendToUser(id, event, data);
    }
  }

  async getAudienceUserIds(userId: string): Promise<{ friendIds: string[]; followerIds: string[] }> {
    const res = await query<{ follower_id: string; is_friend: boolean }>(
      `SELECT f.follower_id::text AS follower_id,
              EXISTS(
                SELECT 1 FROM follows f2
                WHERE f2.follower_id = $1 AND f2.followee_id = f.follower_id
              ) AS is_friend
       FROM follows f
       WHERE f.followee_id = $1
         AND NOT EXISTS (
           SELECT 1 FROM blocks b
           WHERE (b.blocker_id = $1 AND b.blocked_id = f.follower_id)
              OR (b.blocker_id = f.follower_id AND b.blocked_id = $1)
         )`,
      [userId],
    );
    const friendIds: string[] = [];
    const followerIds: string[] = [];
    for (const row of res.rows) {
      followerIds.push(row.follower_id);
      if (row.is_friend) friendIds.push(row.follower_id);
    }
    return { friendIds, followerIds };
  }

  async getActiveRoomMemberIds(roomId: string): Promise<string[]> {
    const res = await query<{ user_id: string }>(
      `SELECT user_id::text AS user_id FROM room_members WHERE room_id = $1 AND left_at IS NULL`,
      [roomId],
    );
    return res.rows.map((r) => r.user_id);
  }

  async broadcastPresence(userId: string, online: boolean): Promise<void> {
    try {
      const { followerIds } = await this.getAudienceUserIds(userId);
      const statusRes = await query<{
        emoji: string | null;
        text: string | null;
        is_busy: boolean | null;
        expires_at: Date | null;
        status_hidden: boolean;
      }>(
        `SELECT us.emoji, us.text, us.is_busy, us.expires_at, u.status_hidden
         FROM users u
         LEFT JOIN user_status us ON us.user_id = u.id
         WHERE u.id = $1`,
        [userId],
      );
      const st = statusRes.rows[0];
      const activeStatus =
        st &&
        !st.status_hidden &&
        (st.emoji || st.text || st.is_busy) &&
        (!st.expires_at || st.expires_at.getTime() > Date.now())
          ? {
              emoji: st.emoji || '',
              text: st.text || '',
              isBusy: Boolean(st.is_busy),
              expiresAt: st.expires_at ? st.expires_at.toISOString() : null,
            }
          : null;

      this.sendToUsers(followerIds, 'presence.update', {
        userId: String(userId),
        online,
        lastSeenAt: new Date().toISOString(),
        status: activeStatus,
      });
    } catch {
      // Ignore transient broadcast failures during shutdown/tests
    }
  }
}

export const realtimeHub = new RealtimeHub();

export async function registerWebSocketRoutes(app: FastifyInstance): Promise<void> {
  app.get('/ws', { websocket: true }, (socket, req) => {
    let authedUserId: string | null = null;
    const url = new URL(req.url || '/ws', 'http://localhost');
    const queryToken = url.searchParams.get('token');

    const authenticate = async (token: string): Promise<boolean> => {
      const user = verifyAccessToken(token);
      if (!user) {
        socket.send(
          JSON.stringify({
            event: 'auth.error',
            data: { message: '登录令牌无效或已过期' },
            serverTimeMs: Date.now(),
          }),
        );
        socket.close(4001, 'auth_expired');
        return false;
      }
      if (authedUserId && authedUserId !== user.id) {
        realtimeHub.removeConnection(authedUserId, socket);
      }
      authedUserId = user.id;
      const cameOnline = realtimeHub.addConnection(user.id, socket);
      await query(`UPDATE users SET last_seen_at = NOW() WHERE id = $1`, [user.id]).catch(() => {});
      socket.send(
        JSON.stringify({
          event: 'auth.ok',
          data: { userId: user.id, username: user.username },
          serverTimeMs: Date.now(),
        }),
      );
      if (cameOnline) {
        void realtimeHub.broadcastPresence(user.id, true);
      }
      return true;
    };

    if (queryToken) {
      void authenticate(queryToken);
    }

    socket.on('message', async (rawBuf: Buffer | string) => {
      try {
        const parsed = JSON.parse(rawBuf.toString()) as { event?: string; data?: Record<string, unknown> };
        const event = parsed.event;
        const data = parsed.data || {};

        if (event === 'auth') {
          const token = typeof data.token === 'string' ? data.token : '';
          await authenticate(token);
          return;
        }

        if (event === 'ping') {
          socket.send(
            JSON.stringify({
              event: 'pong',
              data: {
                clientTimeMs: typeof data.clientTimeMs === 'number' ? data.clientTimeMs : null,
                serverTimeMs: Date.now(),
              },
              serverTimeMs: Date.now(),
            }),
          );
          if (authedUserId) {
            void query(`UPDATE users SET last_seen_at = NOW() WHERE id = $1`, [authedUserId]).catch(() => {});
          }
          return;
        }

        if (!authedUserId) {
          socket.send(
            JSON.stringify({
              event: 'error',
              data: { message: '请先完成认证' },
              serverTimeMs: Date.now(),
            }),
          );
          return;
        }

        if (event === 'dm.typing') {
          const conversationId = String(data.conversationId || '');
          const isTyping = Boolean(data.isTyping);
          if (!/^\d+$/.test(conversationId)) return;
          const memCheck = await query(
            `SELECT 1 FROM conversation_members cm
             JOIN conversations c ON c.id = cm.conversation_id AND c.type = 'dm'
             WHERE cm.conversation_id = $1 AND cm.user_id = $2`,
            [conversationId, authedUserId],
          );
          if (!memCheck.rowCount) return;
          const peerRes = await query<{ user_id: string }>(
            `SELECT user_id::text AS user_id FROM conversation_members
             WHERE conversation_id = $1 AND user_id <> $2`,
            [conversationId, authedUserId],
          );
          for (const r of peerRes.rows) {
            realtimeHub.sendToUser(r.user_id, 'dm.typing', {
              conversationId,
              userId: authedUserId,
              isTyping,
            });
          }
          return;
        }

        if (event === 'room.reaction') {
          const roomId = String(data.roomId || '');
          const emoji = String(data.emoji || '').slice(0, 12);
          if (!/^\d+$/.test(roomId) || !emoji) return;
          const memberIds = await realtimeHub.getActiveRoomMemberIds(roomId);
          if (!memberIds.includes(authedUserId)) return;
          const uRes = await query<{ nickname: string }>(`SELECT nickname FROM users WHERE id = $1`, [authedUserId]);
          realtimeHub.sendToUsers(memberIds, 'room.reaction', {
            roomId,
            userId: authedUserId,
            nickname: uRes.rows[0]?.nickname || '',
            emoji,
          });
          return;
        }

        if (event === 'room.sync_status') {
          const roomId = String(data.roomId || '');
          const detached = Boolean(data.detached);
          if (!/^\d+$/.test(roomId)) return;
          const memberIds = await realtimeHub.getActiveRoomMemberIds(roomId);
          if (!memberIds.includes(authedUserId)) return;
          realtimeHub.sendToUsers(memberIds, 'room.sync_status', {
            roomId,
            userId: authedUserId,
            detached,
          });
        }
      } catch {
        // Ignore malformed JSON frames
      }
    });

    socket.on('close', () => {
      if (authedUserId) {
        const uid = authedUserId;
        const wentOffline = realtimeHub.removeConnection(uid, socket);
        void query(`UPDATE users SET last_seen_at = NOW() WHERE id = $1`, [uid]).catch(() => {});
        if (wentOffline) {
          void realtimeHub.broadcastPresence(uid, false);
        }
      }
    });
  });
}
