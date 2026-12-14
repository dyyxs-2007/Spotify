import { z } from 'zod';

export const TrackPayloadSchema = z.object({
  id: z.string().min(1).max(64),
  name: z.string().min(1).max(200),
  artistNames: z.string().max(200).default(''),
  albumName: z.string().max(200).optional().default(''),
  coverURL: z.string().max(500).optional().default(''),
  duration: z.number().nonnegative().optional().default(0),
});

export type TrackPayload = z.infer<typeof TrackPayloadSchema>;

const BASIC_BLOCKED_WORDS = ['法轮功', '操你妈', '傻逼', 'cnm'];

export function sanitizeText(input: string): string {
  let out = input.trim();
  for (const word of BASIC_BLOCKED_WORDS) {
    if (out.toLowerCase().includes(word.toLowerCase())) {
      const re = new RegExp(word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'gi');
      out = out.replace(re, '***');
    }
  }
  return out;
}

export interface UserStatusDTO {
  emoji: string;
  text: string;
  isBusy: boolean;
  expiresAt: string | null;
}

export interface NowPlayingDTO {
  track: TrackPayload;
  isPlaying: boolean;
  positionMs: number;
  updatedAt: string;
}

export function formatActiveStatus(
  row: {
    status_emoji?: string | null;
    status_text?: string | null;
    status_is_busy?: boolean | null;
    status_expires_at?: Date | string | null;
    status_hidden?: boolean | null;
  },
  viewerIsSelf = true,
): UserStatusDTO | null {
  if (!viewerIsSelf && row.status_hidden) return null;
  const emoji = row.status_emoji || '';
  const text = row.status_text || '';
  const isBusy = Boolean(row.status_is_busy);
  if (!emoji && !text && !isBusy) return null;
  if (row.status_expires_at) {
    const exp = new Date(row.status_expires_at).getTime();
    if (exp <= Date.now()) return null;
    return { emoji, text, isBusy, expiresAt: new Date(exp).toISOString() };
  }
  return { emoji, text, isBusy, expiresAt: null };
}

const NOW_PLAYING_STALE_MS = 10 * 60 * 1000;

export function formatVisibleNowPlaying(
  row: {
    np_track?: TrackPayload | null;
    np_is_playing?: boolean | null;
    np_position_ms?: number | null;
    np_visibility?: string | null;
    np_incognito?: boolean | null;
    np_updated_at?: Date | string | null;
  },
  viewerRelation: 'self' | 'friend' | 'follower' | 'other',
): NowPlayingDTO | null {
  if (!row.np_track) return null;
  if (viewerRelation !== 'self' && row.np_incognito) return null;
  const vis = row.np_visibility || 'friends';
  if (viewerRelation !== 'self') {
    if (vis === 'private') return null;
    if (vis === 'friends' && viewerRelation !== 'friend') return null;
  }
  const updatedMs = row.np_updated_at ? new Date(row.np_updated_at).getTime() : 0;
  const stale = !updatedMs || Date.now() - updatedMs > NOW_PLAYING_STALE_MS;
  if (stale && viewerRelation !== 'self') return null;

  const isPlaying = Boolean(row.np_is_playing) && !stale;
  let positionMs = Number(row.np_position_ms || 0);
  if (isPlaying && updatedMs > 0) {
    const elapsed = Math.max(0, Date.now() - updatedMs);
    const maxMs = row.np_track.duration ? row.np_track.duration * 1000 : Number.MAX_SAFE_INTEGER;
    positionMs = Math.min(maxMs, positionMs + elapsed);
  }
  return {
    track: row.np_track,
    isPlaying,
    positionMs: Math.round(positionMs),
    updatedAt: updatedMs ? new Date(updatedMs).toISOString() : new Date().toISOString(),
  };
}
