import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import WebSocket from 'ws';
import { FastifyInstance } from 'fastify';
import { runMigrations } from '../src/db/migrate';
import { closePool, query } from '../src/db/pool';
import { buildApp } from '../src/app';

const TEST_DB = process.env.TEST_DATABASE_URL || 'postgres://localhost:5432/spotify_social_test';

function waitForEvent(ws: WebSocket, eventName: string, timeoutMs = 4000): Promise<Record<string, unknown>> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`Timeout waiting for WS event: ${eventName}`)), timeoutMs);
    const handler = (raw: WebSocket.RawData) => {
      try {
        const msg = JSON.parse(raw.toString()) as { event?: string; data?: Record<string, unknown> };
        if (msg.event === eventName) {
          clearTimeout(timer);
          ws.off('message', handler);
          resolve(msg.data || {});
        }
      } catch {
        // ignore
      }
    };
    ws.on('message', handler);
  });
}

describe('Spotify Social Server Integration', () => {
  let app: FastifyInstance;
  let baseUrl: string;
  let wsUrl: string;

  let aliceToken = '';
  let aliceRefresh = '';
  let aliceId = '';
  let bobToken = '';
  let bobId = '';
  let charlieToken = '';
  let charlieId = '';

  const sampleTrack = {
    id: '1973665667',
    name: '海屿你',
    artistNames: '小阿七',
    albumName: '海屿你',
    coverURL: 'https://p1.music.126.net/sample.jpg',
    duration: 215,
  };

  beforeAll(async () => {
    process.env.DATABASE_URL = TEST_DB;
    await runMigrations(TEST_DB);
    await query(
      `TRUNCATE room_queue, room_members, rooms, messages, conversation_members, conversations,
                now_playing, user_status, blocks, follows, refresh_tokens, users RESTART IDENTITY CASCADE`,
    );
    app = await buildApp({ logger: false, disableRateLimit: true });
    const addr = await app.listen({ port: 0, host: '127.0.0.1' });
    baseUrl = addr;
    wsUrl = addr.replace('http://', 'ws://') + '/ws';
  });

  afterAll(async () => {
    await app.close();
    await closePool();
  });

  async function api(path: string, opts?: { method?: string; token?: string; body?: unknown }) {
    const headers: Record<string, string> = {};
    if (opts?.token) headers.Authorization = `Bearer ${opts.token}`;
    if (opts?.body !== undefined) headers['Content-Type'] = 'application/json';
    const res = await fetch(`${baseUrl}${path}`, {
      method: opts?.method || 'GET',
      headers,
      body: opts?.body !== undefined ? JSON.stringify(opts.body) : undefined,
    });
    const json = (await res.json()) as Record<string, unknown>;
    return { status: res.status, json };
  }

  it('GET /health returns ok with serverTimeMs', async () => {
    const res = await api('/health');
    expect(res.status).toBe(200);
    expect(res.json.status).toBe('ok');
    expect(typeof res.json.serverTimeMs).toBe('number');
  });

  it('M1: Register, duplicate check, login, refresh rotation, profile update & search', async () => {
    const regA = await api('/api/auth/register', {
      method: 'POST',
      body: { username: 'alice_music', password: 'password123', nickname: 'Alice', email: 'alice@example.com' },
    });
    expect(regA.status).toBe(201);
    aliceToken = String(regA.json.accessToken);
    aliceRefresh = String(regA.json.refreshToken);
    aliceId = String((regA.json.user as { id: string }).id);

    const dup = await api('/api/auth/register', {
      method: 'POST',
      body: { username: 'ALICE_MUSIC', password: 'password123' },
    });
    expect(dup.status).toBe(409);

    const badLogin = await api('/api/auth/login', {
      method: 'POST',
      body: { account: 'alice_music', password: 'wrong' },
    });
    expect(badLogin.status).toBe(401);

    const regB = await api('/api/auth/register', {
      method: 'POST',
      body: { username: 'bob_beats', password: 'password123', nickname: 'Bob' },
    });
    expect(regB.status).toBe(201);
    bobToken = String(regB.json.accessToken);
    bobId = String((regB.json.user as { id: string }).id);

    const regC = await api('/api/auth/register', {
      method: 'POST',
      body: { username: 'charlie_jazz', password: 'password123', nickname: 'Charlie' },
    });
    charlieToken = String(regC.json.accessToken);
    charlieId = String((regC.json.user as { id: string }).id);

    // Refresh token rotation
    const refreshed = await api('/api/auth/refresh', { method: 'POST', body: { refreshToken: aliceRefresh } });
    expect(refreshed.status).toBe(200);
    aliceToken = String(refreshed.json.accessToken);
    const oldReuse = await api('/api/auth/refresh', { method: 'POST', body: { refreshToken: aliceRefresh } });
    expect(oldReuse.status).toBe(401);

    // Profile update & search
    const patch = await api('/api/users/me', {
      method: 'PATCH',
      token: aliceToken,
      body: { bio: '深夜写代码听歌' },
    });
    expect(patch.status).toBe(200);
    expect((patch.json.user as { bio: string }).bio).toBe('深夜写代码听歌');

    const search = await api('/api/users/search?q=bob', { token: aliceToken });
    expect(search.status).toBe(200);
    expect((search.json.users as Array<{ username: string }>).some((u) => u.username === 'bob_beats')).toBe(true);
  });

  it('M3: Mutual follow automatically establishes friendship & block clears follows', async () => {
    // Non-friend cannot DM yet
    const dmBlocked = await api('/api/dm/conversations', {
      method: 'POST',
      token: aliceToken,
      body: { peerId: bobId },
    });
    expect(dmBlocked.status).toBe(403);

    // Alice follows Bob (one-way -> not friend yet)
    const f1 = await api(`/api/social/follow/${bobId}`, { method: 'POST', token: aliceToken });
    expect(f1.status).toBe(200);
    expect(f1.json.isFollowing).toBe(true);
    expect(f1.json.isFriend).toBe(false);

    // Bob follows Alice -> mutual follow = automatic friends!
    const f2 = await api(`/api/social/follow/${aliceId}`, { method: 'POST', token: bobToken });
    expect(f2.status).toBe(200);
    expect(f2.json.isFollowing).toBe(true);
    expect(f2.json.isFriend).toBe(true);

    const friends = await api('/api/social/friends', { token: aliceToken });
    expect(friends.status).toBe(200);
    expect((friends.json.friends as Array<{ id: string }>).map((u) => u.id)).toContain(bobId);

    // Block Charlie clears follows
    await api(`/api/social/follow/${charlieId}`, { method: 'POST', token: aliceToken });
    await api(`/api/social/block/${charlieId}`, { method: 'POST', token: aliceToken });
    const searchBlocked = await api('/api/users/search?q=charlie', { token: aliceToken });
    expect((searchBlocked.json.users as unknown[]).length).toBe(0);
    await api(`/api/social/block/${charlieId}`, { method: 'DELETE', token: aliceToken });
  });

  it('M4 & M5: WebSocket presence, GitHub status, Now Playing visibility, DMs with dedup & read receipts', async () => {
    const wsAlice = new WebSocket(`${wsUrl}?token=${aliceToken}`);
    const wsBob = new WebSocket(`${wsUrl}?token=${bobToken}`);
    await Promise.all([waitForEvent(wsAlice, 'auth.ok'), waitForEvent(wsBob, 'auth.ok')]);

    // Ping/pong for clock sync
    const pongPromise = waitForEvent(wsAlice, 'pong');
    wsAlice.send(JSON.stringify({ event: 'ping', data: { clientTimeMs: 123456 } }));
    const pong = await pongPromise;
    expect(pong.clientTimeMs).toBe(123456);
    expect(typeof pong.serverTimeMs).toBe('number');

    // GitHub-style status pushes presence.update to Bob
    const presencePromise = waitForEvent(wsBob, 'presence.update');
    const stRes = await api('/api/status', {
      method: 'PUT',
      token: aliceToken,
      body: { emoji: '🎧', text: '写代码中，别打扰', isBusy: true, clearAfter: '4h' },
    });
    expect(stRes.status).toBe(200);
    const pushedPresence = await presencePromise;
    expect((pushedPresence.status as { emoji: string; isBusy: boolean }).emoji).toBe('🎧');
    expect((pushedPresence.status as { isBusy: boolean }).isBusy).toBe(true);

    // Now Playing pushes to friend Bob
    const npPromise = waitForEvent(wsBob, 'nowplaying.update');
    const npRes = await api('/api/now-playing', {
      method: 'PUT',
      token: aliceToken,
      body: { track: sampleTrack, isPlaying: true, positionMs: 15000, visibility: 'friends' },
    });
    expect(npRes.status).toBe(200);
    const pushedNP = await npPromise;
    expect(((pushedNP.nowPlaying as { track: { id: string } }).track).id).toBe(sampleTrack.id);

    // Open DM & send text + track card + dedup
    const dmConv = await api('/api/dm/conversations', {
      method: 'POST',
      token: aliceToken,
      body: { peerId: bobId },
    });
    expect(dmConv.status).toBe(200);
    const convId = String((dmConv.json.conversation as { id: string }).id);

    const dmWsPromise = waitForEvent(wsBob, 'dm.message');
    const m1 = await api(`/api/dm/conversations/${convId}/messages`, {
      method: 'POST',
      token: aliceToken,
      body: { clientMsgId: 'msg-unique-1', type: 'text', body: '一起听歌吗？' },
    });
    expect(m1.status).toBe(201);
    const pushedDM = await dmWsPromise;
    expect(pushedDM.body).toBe('一起听歌吗？');

    // Duplicate clientMsgId does not double-insert
    const m1Dup = await api(`/api/dm/conversations/${convId}/messages`, {
      method: 'POST',
      token: aliceToken,
      body: { clientMsgId: 'msg-unique-1', type: 'text', body: '一起听歌吗？' },
    });
    expect(m1Dup.status).toBe(200);
    expect(m1Dup.json.duplicate).toBe(true);

    // Track share card
    const m2 = await api(`/api/dm/conversations/${convId}/messages`, {
      method: 'POST',
      token: aliceToken,
      body: { clientMsgId: 'msg-track-2', type: 'track', payload: sampleTrack },
    });
    expect(m2.status).toBe(201);
    const m2Id = String((m2.json.message as { id: string }).id);

    // Bob sees unread = 2, then marks read -> Alice receives dm.read
    const bobConvs = await api('/api/dm/conversations', { token: bobToken });
    expect(bobConvs.json.totalUnread).toBe(2);

    const readWsPromise = waitForEvent(wsAlice, 'dm.read');
    await api(`/api/dm/conversations/${convId}/read`, {
      method: 'POST',
      token: bobToken,
      body: { lastReadMessageId: m2Id },
    });
    const pushedRead = await readWsPromise;
    expect(String(pushedRead.lastReadMessageId)).toBe(m2Id);

    // Delta sync afterId
    const m1Id = String((m1.json.message as { id: string }).id);
    const delta = await api(`/api/dm/conversations/${convId}/messages?afterId=${m1Id}`, { token: bobToken });
    expect((delta.json.messages as Array<{ id: string }>).length).toBe(1);
    expect((delta.json.messages as Array<{ id: string }>)[0].id).toBe(m2Id);

    wsAlice.close();
    wsBob.close();
  });

  it('M6: Listen Together room creation, invite join, synced playback, queue, chat, host transfer & close', async () => {
    const wsAlice = new WebSocket(`${wsUrl}?token=${aliceToken}`);
    const wsBob = new WebSocket(`${wsUrl}?token=${bobToken}`);
    await Promise.all([waitForEvent(wsAlice, 'auth.ok'), waitForEvent(wsBob, 'auth.ok')]);

    // Alice creates room
    const created = await api('/api/rooms', {
      method: 'POST',
      token: aliceToken,
      body: { name: '深夜电台', privacy: 'friends', controlMode: 'host_only' },
    });
    expect(created.status).toBe(201);
    const room = created.json.room as { id: string; inviteCode: string; version: number };
    expect(room.inviteCode.length).toBe(6);

    // Bob joins via invite code
    const memberJoinedPromise = waitForEvent(wsAlice, 'room.member');
    const joined = await api('/api/rooms/join', {
      method: 'POST',
      token: bobToken,
      body: { inviteCode: room.inviteCode },
    });
    expect(joined.status).toBe(200);
    const memberEvent = await memberJoinedPromise;
    expect(memberEvent.action).toBe('joined');

    // Non-host Bob blocked from playback in host_only mode
    const bobBlocked = await api(`/api/rooms/${room.id}/playback`, {
      method: 'POST',
      token: bobToken,
      body: { action: 'switch', track: sampleTrack },
    });
    expect(bobBlocked.status).toBe(403);

    // Host Alice switches track -> Bob gets room.state with version=2 and pre-buffer lead window
    const statePromise = waitForEvent(wsBob, 'room.state');
    const switched = await api(`/api/rooms/${room.id}/playback`, {
      method: 'POST',
      token: aliceToken,
      body: { action: 'switch', track: sampleTrack, expectedVersion: room.version },
    });
    expect(switched.status).toBe(200);
    const pushedState = await statePromise;
    expect(pushedState.version).toBe(2);
    expect(pushedState.isPlaying).toBe(true);
    expect(Number(pushedState.startedAtServerMs)).toBeGreaterThan(Date.now() - 500);

    // Stale expectedVersion returns 409 conflict
    const conflict = await api(`/api/rooms/${room.id}/playback`, {
      method: 'POST',
      token: aliceToken,
      body: { action: 'pause', positionMs: 5000, expectedVersion: 1 },
    });
    expect(conflict.status).toBe(409);

    // Bob adds track to shared queue & sends room chat
    const queuePromise = waitForEvent(wsAlice, 'room.queue');
    const qRes = await api(`/api/rooms/${room.id}/queue`, {
      method: 'POST',
      token: bobToken,
      body: { track: sampleTrack },
    });
    expect(qRes.status).toBe(201);
    const pushedQueue = await queuePromise;
    expect((pushedQueue.queue as unknown[]).length).toBe(1);

    const chatPromise = waitForEvent(wsAlice, 'room.chat');
    const cRes = await api(`/api/rooms/${room.id}/messages`, {
      method: 'POST',
      token: bobToken,
      body: { body: '这首歌好听！' },
    });
    expect(cRes.status).toBe(201);
    const pushedChat = await chatPromise;
    expect(pushedChat.body).toBe('这首歌好听！');

    // Host Alice leaves -> Bob automatically becomes host!
    const leave1 = await api(`/api/rooms/${room.id}/leave`, { method: 'POST', token: aliceToken });
    expect(leave1.status).toBe(200);
    expect(leave1.json.closed).toBe(false);
    expect(leave1.json.newHostId).toBe(bobId);

    // Bob leaves -> Room auto-closes!
    const leave2 = await api(`/api/rooms/${room.id}/leave`, { method: 'POST', token: bobToken });
    expect(leave2.status).toBe(200);
    expect(leave2.json.closed).toBe(true);

    wsAlice.close();
    wsBob.close();
  });

  it('Avatar upload/fetch/delete + Change Password & Recovery Code Password Reset', async () => {
    // 1. Upload custom avatar & verify binary fetch
    const fakeJpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, ...Array(64).fill(0x42), 0xff, 0xd9]);
    const up = await api('/api/users/me/avatar', {
      method: 'POST',
      token: aliceToken,
      body: { imageBase64: fakeJpeg.toString('base64'), mimeType: 'image/jpeg' },
    });
    expect(up.status).toBe(200);
    const avatarUrl = String((up.json.user as { avatarUrl: string }).avatarUrl);
    expect(avatarUrl).toContain(`/api/users/${aliceId}/avatar`);

    const imgResp = await fetch(`${baseUrl}${avatarUrl}`);
    expect(imgResp.status).toBe(200);
    expect(imgResp.headers.get('content-type')).toContain('image/jpeg');
    expect((await imgResp.arrayBuffer()).byteLength).toBe(fakeJpeg.length);

    const del = await api('/api/users/me/avatar', { method: 'DELETE', token: aliceToken });
    expect(del.status).toBe(200);
    expect((del.json.user as { avatarUrl: string | null }).avatarUrl).toBeNull();

    // 2. Regenerate recovery code & reset forgotten password
    const rec = await api('/api/auth/recovery-code/reset', { method: 'POST', token: aliceToken, body: {} });
    expect(rec.status).toBe(200);
    const code1 = String(rec.json.recoveryCode);
    expect(code1).toMatch(/^SPFY-[A-Z0-9]{4}-[A-Z0-9]{4}$/);

    const reset = await api('/api/auth/reset-password', {
      method: 'POST',
      body: { account: 'alice_music', recoveryCode: code1.toLowerCase().replace(/-/g, ''), newPassword: 'NewPassword999' },
    });
    expect(reset.status).toBe(200);
    expect(String(reset.json.recoveryCode)).not.toBe(code1);

    // Old password fails, new password succeeds
    const oldLogin = await api('/api/auth/login', {
      method: 'POST',
      body: { account: 'alice_music', password: 'password123' },
    });
    expect(oldLogin.status).toBe(401);

    const newLogin = await api('/api/auth/login', {
      method: 'POST',
      body: { account: 'alice_music', password: 'NewPassword999' },
    });
    expect(newLogin.status).toBe(200);
    aliceToken = String(newLogin.json.accessToken);
  });

  it('Enhancements: Banner upload, status_hidden visibility, security question reset & cloud library sync', async () => {
    // 1. Custom profile banner upload / binary fetch / delete
    const fakeBanner = Buffer.from([0xff, 0xd8, 0xff, 0xe0, ...Array(96).fill(0x55), 0xff, 0xd9]);
    const upBanner = await api('/api/users/me/banner', {
      method: 'POST',
      token: aliceToken,
      body: { imageBase64: fakeBanner.toString('base64'), mimeType: 'image/jpeg' },
    });
    expect(upBanner.status).toBe(200);
    const bannerUrl = String((upBanner.json.user as { bannerUrl: string }).bannerUrl);
    expect(bannerUrl).toContain(`/api/users/${aliceId}/banner`);

    const bannerResp = await fetch(`${baseUrl}${bannerUrl}`);
    expect(bannerResp.status).toBe(200);
    expect((await bannerResp.arrayBuffer()).byteLength).toBe(fakeBanner.length);

    const delBanner = await api('/api/users/me/banner', { method: 'DELETE', token: aliceToken });
    expect(delBanner.status).toBe(200);
    expect((delBanner.json.user as { bannerUrl: string | null }).bannerUrl).toBeNull();

    // 2. Hide personal status: self still sees status + statusHidden=true, Bob sees status=null
    await api('/api/status', {
      method: 'PUT',
      token: aliceToken,
      body: { emoji: '✨', text: '灵感爆发中', isBusy: false, clearAfter: 'never' },
    });
    const hideRes = await api('/api/status/visibility', {
      method: 'PUT',
      token: aliceToken,
      body: { hidden: true },
    });
    expect(hideRes.status).toBe(200);
    expect(hideRes.json.statusHidden).toBe(true);

    const selfProfile = await api('/api/users/me', { token: aliceToken });
    expect((selfProfile.json.user as { statusHidden: boolean }).statusHidden).toBe(true);
    expect(((selfProfile.json.user as { status: { text: string } }).status).text).toBe('灵感爆发中');

    const peerView = await api(`/api/users/${aliceId}`, { token: bobToken });
    expect((peerView.json.user as { status: unknown }).status).toBeNull();

    const unhideRes = await api('/api/status/visibility', {
      method: 'PUT',
      token: aliceToken,
      body: { hidden: false },
    });
    expect(unhideRes.status).toBe(200);
    const peerViewUnhidden = await api(`/api/users/${aliceId}`, { token: bobToken });
    expect(((peerViewUnhidden.json.user as { status: { text: string } }).status).text).toBe('灵感爆发中');

    // 3. Security question setup, lookup, and password reset
    const setQ = await api('/api/auth/security-question', {
      method: 'PUT',
      token: aliceToken,
      body: { password: 'NewPassword999', securityQuestion: '我最喜欢的歌手是谁？', securityAnswer: '  周杰伦  ' },
    });
    expect(setQ.status).toBe(200);
    expect((setQ.json.user as { hasSecurityQuestion: boolean }).hasSecurityQuestion).toBe(true);

    const opts = await api('/api/auth/recovery-options?account=alice_music');
    expect(opts.status).toBe(200);
    expect(opts.json.hasSecurityQuestion).toBe(true);
    expect(opts.json.securityQuestion).toBe('我最喜欢的歌手是谁？');

    const badReset = await api('/api/auth/reset-password', {
      method: 'POST',
      body: { account: 'alice_music', securityAnswer: '错答案', newPassword: 'AnotherPassword1' },
    });
    expect(badReset.status).toBe(401);

    const okReset = await api('/api/auth/reset-password', {
      method: 'POST',
      body: { account: 'alice_music', securityAnswer: '周杰伦', newPassword: 'SecurityPass2026' },
    });
    expect(okReset.status).toBe(200);

    const relogin = await api('/api/auth/login', {
      method: 'POST',
      body: { account: 'alice_music', password: 'SecurityPass2026' },
    });
    expect(relogin.status).toBe(200);
    aliceToken = String(relogin.json.accessToken);

    // 4. Cloud library sync (PUT + GET)
    const sampleLib = {
      likedTracks: [{ id: '12345', name: '夜曲', artistNames: '周杰伦' }],
      userPlaylists: [{ id: 'pl_1', name: '深夜歌单', tracks: [] }],
    };
    const putLib = await api('/api/users/me/library', {
      method: 'PUT',
      token: aliceToken,
      body: { library: sampleLib },
    });
    expect(putLib.status).toBe(200);
    expect(typeof putLib.json.updatedAt).toBe('string');

    const getLib = await api('/api/users/me/library', { token: aliceToken });
    expect(getLib.status).toBe(200);
    expect(((getLib.json.library as { likedTracks: Array<{ id: string }> }).likedTracks)[0].id).toBe('12345');
  });
});
