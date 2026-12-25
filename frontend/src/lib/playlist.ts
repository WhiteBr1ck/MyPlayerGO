import { useEffect, useState } from 'react';
import type { MediaItem } from '../types/app';
import { desktopBridge, isMyGoDesktop, onDesktopEvent, type NowPlaying } from './bridge';
import { playablePath } from './servers';

/** One file of the player's list (Go: service.PlaylistItem). */
export interface PlaylistItem {
  title: string;
  sub?: string;
  thumbUrl?: string;
  durationSec?: number;
  progress?: number;
  watched?: boolean;
  path: string;
  serverId: string;
  mediaId: string;
  remoteId?: string;
  logoUrl?: string;
  playTitle?: string;
  hasBlurayMenu?: boolean;
}

/** The player's list (Go: service.PlaylistState). */
export interface PlaylistState {
  title: string;
  items: PlaylistItem[];
  /** -1 while a file put next plays; the list goes on from `after`. */
  current: number;
  after: number;
  next: PlaylistItem[];
  playing?: PlaylistItem;
  audio: boolean;
  image?: boolean;
  loading?: boolean;
  hasPrev: boolean;
  hasNext: boolean;
  auto: boolean;
  shuffle: boolean;
  repeat: '' | 'all' | 'one';
}

export function toPlaylistItem(m: MediaItem): PlaylistItem {
  return {
    title: m.title,
    sub: m.episodeLabel || undefined,
    thumbUrl: m.backdropUrl || m.posterUrl || undefined,
    durationSec: m.durationSec || undefined,
    progress: m.progress || undefined,
    path: playablePath(m),
    serverId: m.serverId,
    mediaId: m.id,
    remoteId: m.remoteId || undefined,
    logoUrl: m.logoUrl || undefined,
    playTitle: m.episodeLabel ? `${m.originalTitle || m.title} ${m.episodeLabel}` : m.title,
    hasBlurayMenu: m.hasBlurayMenu || undefined,
  };
}

/** The list, live, in the player's pages. */
export function usePlaylist(): PlaylistState | null {
  const [st, setSt] = useState<PlaylistState | null>(null);
  useEffect(() => {
    if (!isMyGoDesktop()) return;
    let live = true;
    let heard = false;
    const off = onDesktopEvent<PlaylistState>('myplayergo:playlist', (s) => {
      heard = true;
      setSt(s);
    });
    void desktopBridge
      .playlistGet()
      .then((s) => live && !heard && setSt(s))
      .catch(() => {});
    return () => {
      live = false;
      off();
    };
  }, []);
  return st;
}

/* Whether the player is open, for the menus of the library. */
let running = false;
let watching = false;

/** Whether something plays, so that a file can be put next. */
export function playerRunning(): boolean {
  if (!watching && isMyGoDesktop()) {
    watching = true;
    const take = (p: NowPlaying) => (running = p.running);
    void desktopBridge.getNowPlaying().then(take).catch(() => {});
    onDesktopEvent<NowPlaying>('myplayergo:now-playing', take);
  }
  return running;
}
