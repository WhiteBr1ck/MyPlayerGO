import { playerRunning, toPlaylistItem } from '../../lib/playlist';
import React, { createContext, useCallback, useContext, useEffect, useLayoutEffect, useMemo, useReducer, useRef, useState } from 'react';
import { useApp } from '../../context/AppStore';
import { desktopBridge, errorMessage } from '../../lib/bridge';
import { useBack } from '../../lib/back';
import { mainScroll, onForget, takePlace, toPlace, useChanged, type Place } from '../../lib/pages';
import { playablePath } from '../../lib/servers';
import { t, useT } from '../../i18n';
import type { MenuEntry } from '../ui/ContextMenu';
import { useDownloadActions } from '../DownloadControls';
import { canDownload, msKey, requestFromMS } from '../../lib/downloads';
import type { MediaItem, MSItem, MSQuery, MSSource } from '../../types/app';

/* ---------- Pages of a media server, stacked ---------- */

export type MSRoute =
  | { kind: 'item'; serverId: string; id: string; seed?: MSItem }
  | { kind: 'series'; serverId: string; id: string; seed?: MSItem; seasonId?: string }
  | { kind: 'library'; serverId: string; view: MSItem }
  | { kind: 'list'; serverId: string; title: string; query: MSQuery; items?: MSItem[]; wide?: boolean }
  | { kind: 'person'; serverId: string; id: string; name: string; imageUrl?: string };

interface MSNav {
  /** entry: the page this place was opened for (a pinned library): back leaves it for the page before. */
  push: (r: MSRoute, entry?: boolean) => void;
  back: () => void;
  depth: number;
}

const MSNavContext = createContext<MSNav>({ push: () => {}, back: () => {}, depth: 0 });

export function useMSNav(): MSNav {
  return useContext(MSNavContext);
}

/** The route an item opens. */
export function routeFor(item: MSItem): MSRoute {
  switch (item.type) {
    case 'Series':
      return { kind: 'series', serverId: item.serverId, id: item.id, seed: item };
    case 'Season':
      return { kind: 'series', serverId: item.serverId, id: item.seriesId || item.id, seasonId: item.id };
    case 'BoxSet':
    case 'Folder':
    case 'CollectionFolder':
    case 'UserView':
      return { kind: 'library', serverId: item.serverId, view: item };
    default:
      return { kind: 'item', serverId: item.serverId, id: item.id, seed: item };
  }
}

/**
 * Hosts a stack of media-server pages over a root page (a server's home, the
 * hybrid home): opening an item pushes its page; back (the button, Backspace,
 * the mouse's back button) pops it. `render` draws a route.
 */
/** Whether this level of the stack is the one shown (the others stay
 * mounted, hidden): page effects such as the dark theme follow it. */
const MSVisibleContext = createContext(true);

export const MSStack: React.FC<{ root: React.ReactNode; render: (r: MSRoute) => React.ReactNode; resetKey?: string }> = ({ root, render, resetKey }) => {
  const [stack, setStack] = useState<MSRoute[]>([]);
  // Where each level was scrolled to (index 0: the root), so back returns
  // to the same place. Pages under the top stay mounted (hidden): going
  // back shows them as they were, without loading them again.
  const places = useRef<Place[]>([]);
  const entered = useRef(false);
  const { goBack } = useApp();
  useChanged(() => {
    entered.current = false;
    setStack([]);
  }, [resetKey]);
  const nav = useMemo<MSNav>(
    () => ({
      push: (r, entry) => {
        if (entry) entered.current = true;
        places.current[stack.length] = takePlace();
        setStack((s) => [...s, r]);
      },
      back: () => {
        if (stack.length === 1 && entered.current && goBack()) return;
        entered.current = false;
        setStack((s) => s.slice(0, -1));
      },
      depth: stack.length,
    }),
    [stack.length, goBack],
  );
  useBack(nav.back, stack.length > 0);
  // A new page starts at the top; going back restores where that level was.
  const depthSeen = useRef(-1);
  useLayoutEffect(() => {
    const d = stack.length;
    // The same level: a kept page is shown again, at the place the stage gives it.
    if (d === depthSeen.current) return;
    if (d > depthSeen.current) mainScroll()?.scrollTo({ top: 0 });
    else toPlace(places.current[d]);
    depthSeen.current = d;
  }, [stack.length]);
  const top = stack.length - 1;
  // Which way the page on top came: kept until the stack moves again, so
  // drawing the stack once more doesn't slide the page in a second time.
  const moved = useRef({ depth: 0, back: false });
  if (moved.current.depth !== stack.length) moved.current = { depth: stack.length, back: stack.length < moved.current.depth };
  return (
    <MSNavContext.Provider value={nav}>
      <MSVisibleContext.Provider value={top < 0}>
        <div style={{ display: top >= 0 ? 'none' : undefined }}>{root}</div>
      </MSVisibleContext.Provider>
      {stack.map((r, i) => (
        <MSVisibleContext.Provider key={i} value={i === top}>
          <div className={i === top ? (moved.current.back ? 'anim-fade' : 'anim-dir-forward') : undefined} style={{ display: i === top ? undefined : 'none' }}>
            {render(r)}
          </div>
        </MSVisibleContext.Provider>
      ))}
    </MSNavContext.Provider>
  );
};

/**
 * While a page is shown, the canvas takes a dark, cinematic theme (the top
 * bar included): a film's page is its backdrop, edge to edge.
 */
export function useImmersive(want = true) {
  const visible = useContext(MSVisibleContext);
  const on = want && visible;
  // Before the paint: the first frame of either page is in its own theme.
  useLayoutEffect(() => {
    if (!on) return;
    immersive.pages++;
    showImmersive();
    return () => {
      immersive.pages--;
      showImmersive();
    };
  }, [on]);
}

/** The dark pages shown now (one may lie on another), and what the caption
 * buttons were last told. */
const immersive = { pages: 0, caption: false, asked: false };

function showImmersive() {
  const dark = immersive.pages > 0;
  const main = document.querySelector('main');
  if (main && main.hasAttribute('data-immersive') !== dark) {
    if (dark) {
      main.setAttribute('data-theme', 'dark');
      main.setAttribute('data-immersive', '');
    } else {
      // The canvas fades to dark, but is back at once: a light page over a
      // canvas still fading out of the dark looks like a flash.
      main.style.transition = 'none';
      main.removeAttribute('data-theme');
      main.removeAttribute('data-immersive');
      void main.offsetWidth;
      main.style.transition = '';
    }
  }
  // One call for a page that takes over from another, and in order.
  if (immersive.asked || !desktopBridge.isDesktop()) return;
  immersive.asked = true;
  queueMicrotask(() => {
    immersive.asked = false;
    const now = immersive.pages > 0;
    if (now === immersive.caption) return;
    immersive.caption = now;
    void desktopBridge.setCaptionDark(now).catch(() => {});
  });
}

/** The list of a genre, a studio or a tag of a server. */
export function linkRoute(serverId: string, kind: 'genre' | 'studio' | 'tag' | 'year', name: string, id?: string): MSRoute {
  const base: MSQuery = { recursive: true, types: ['Movie', 'Series'], sortBy: 'premiere', sortOrder: 'desc' };
  if (kind === 'genre') return { kind: 'list', serverId, title: name, query: { ...base, genres: [name] } };
  if (kind === 'studio') return { kind: 'list', serverId, title: name, query: { ...base, studioIds: id ? [id] : [] } };
  if (kind === 'year') return { kind: 'list', serverId, title: t('ms.yearTitle', { year: name }), query: { ...base, years: [Number(name)] } };
  return { kind: 'list', serverId, title: `#${name}`, query: { ...base, tags: [name] } };
}

/* ---------- User data changed here (favourite, watched) ---------- */

type Override = Partial<Pick<MSItem, 'played' | 'favorite' | 'positionSec'>>;
const overrides = new Map<string, Override>();
const listeners = new Set<() => void>();

function keyOf(serverId: string, id: string) {
  return `${serverId}|${id}`;
}

onForget(() => overrides.clear());

/** The server knows better now how far an item was watched. */
export function dropMSPlayed(serverId: string, id: string) {
  const k = keyOf(serverId, id);
  const o = overrides.get(k);
  if (!o || (o.played === undefined && o.positionSec === undefined)) return;
  if (o.favorite === undefined) overrides.delete(k);
  else overrides.set(k, { favorite: o.favorite });
  listeners.forEach((f) => f());
}

export function setMSOverride(serverId: string, id: string, patch: Override) {
  overrides.set(keyOf(serverId, id), { ...overrides.get(keyOf(serverId, id)), ...patch });
  listeners.forEach((f) => f());
}

/** What the user changed of an item since it was fetched. */
export function msOverride(serverId: string, id: string): Override | undefined {
  return overrides.get(keyOf(serverId, id));
}

/** The item with what the user changed since it was fetched. */
export function useMSItem<T extends MSItem | null | undefined>(item: T): T {
  const [, force] = useReducer((x: number) => x + 1, 0);
  useEffect(() => {
    listeners.add(force);
    return () => {
      listeners.delete(force);
    };
  }, []);
  if (!item) return item;
  const o = overrides.get(keyOf(item.serverId, item.id));
  return (o ? { ...item, ...o } : item) as T;
}

/** Re-renders when any user data changes (lists that filter on it). */
export function useMSOverridesVersion(): number {
  const [v, bump] = useReducer((x: number) => x + 1, 0);
  useEffect(() => {
    listeners.add(bump);
    return () => {
      listeners.delete(bump);
    };
  }, []);
  return v;
}

/* ---------- Playing and acting on items ---------- */

/** A playable item's MediaItem, with the server's resume point. */
export function msMedia(item: MSItem): MediaItem | null {
  if (!item.media) return null;
  const m = item.media;
  const dur = item.runtimeSec || m.durationSec;
  const pos = item.positionSec ?? 0;
  return {
    ...m,
    title: item.type === 'Episode' ? item.name : m.title,
    originalTitle: item.seriesName || m.originalTitle,
    durationSec: dur,
    progress: item.played ? 0 : dur > 0 && pos > 0 ? pos / dur : 0,
    posterUrl: m.posterUrl || item.posterUrl || undefined,
    logoUrl: item.logoUrl || undefined,
    backdropUrl: item.thumbUrl || item.backdropUrl || m.backdropUrl,
  };
}

/** Something MyPlayerGO's generated artwork can draw a cover for. */
export function msArt(item: MSItem): MediaItem {
  return {
    id: `${item.serverId}-${item.id}`,
    title: item.seriesName && item.type === 'Episode' ? item.seriesName : item.name,
    originalTitle: item.originalTitle || '',
    year: item.year || 0,
    kind: item.type === 'Series' || item.type === 'Episode' ? 'series' : 'movie',
    resolution: '',
    hdrFormat: 'SDR',
    container: 'FILE',
  } as unknown as MediaItem;
}

export function useMSActions() {
  const app = useApp();
  const tr = useT();
  const { playItem, showToast, openMediaInfo, openSpeedTest } = app;
  const downloads = useDownloadActions();
  playerRunning(); // starts watching, so that the first menu knows

  const play = useCallback(
    async (item: MSItem, opts?: { fromStart?: boolean; source?: MSSource; blurayMenu?: boolean }) => {
      try {
        let target: MSItem | null = item;
        if (item.type === 'Series') {
          target = await desktopBridge.msNextUp(item.serverId, item.id);
          if (!target) {
            const eps = await desktopBridge.msEpisodes(item.serverId, item.id, '');
            target = eps.find((e) => !e.played) ?? eps[0] ?? null;
          }
        } else if (item.type === 'Season') {
          const eps = await desktopBridge.msEpisodes(item.serverId, item.seriesId || '', item.id);
          target = eps.find((e) => !e.played) ?? eps[0] ?? null;
        }
        const base = target ? msMedia(target) : null;
        if (!base) {
          showToast(t('ms.nothingPlayable'));
          return;
        }
        // Another version of the film (its own file): same item, same resume point.
        const src = opts?.source;
        const m: MediaItem =
          src?.streamUrl && target === item ? { ...base, streamUrl: src.streamUrl, hasBlurayMenu: Boolean(src.disc), container: (src.disc ? 'ISO' : (src.container || base.container).toUpperCase()) as MediaItem['container'] } : base;
        playItem(m, { fromStart: opts?.fromStart, serverResume: true, blurayMenu: opts?.blurayMenu });
      } catch (e) {
        showToast(errorMessage(e));
      }
    },
    [playItem, showToast],
  );

  const setFavorite = useCallback(
    (item: MSItem, fav: boolean) => {
      setMSOverride(item.serverId, item.id, { favorite: fav });
      desktopBridge.msSetFavorite(item.serverId, item.id, fav).catch((e) => {
        setMSOverride(item.serverId, item.id, { favorite: !fav });
        showToast(errorMessage(e));
      });
    },
    [showToast],
  );

  const setPlayed = useCallback(
    (item: MSItem, played: boolean) => {
      setMSOverride(item.serverId, item.id, { played, ...(played ? { positionSec: 0 } : {}) });
      desktopBridge.msSetPlayed(item.serverId, item.id, played).catch((e) => {
        setMSOverride(item.serverId, item.id, { played: !played });
        showToast(errorMessage(e));
      });
    },
    [showToast],
  );

  const menu = useCallback(
    (item: MSItem, open?: () => void): MenuEntry[] => {
      const playable = Boolean(item.media) || item.type === 'Series' || item.type === 'Season';
      const resumable = Boolean(item.media) && (item.positionSec ?? 0) > 30 && !item.played;
      const m = item.media ? msMedia(item) : null;
      const entries: MenuEntry[] = [];
      if (playable) entries.push({ label: resumable ? tr('menus.continuePlay') : item.type === 'Series' ? tr('ms.playNextEp') : tr('common.play'), icon: 'play', onSelect: () => void play(item) });
      if (resumable) entries.push({ label: tr('detail.fromStart'), icon: 'rewind', onSelect: () => void play(item, { fromStart: true }) });
      if (m && playerRunning()) entries.push({ label: tr('menus.playNext'), icon: 'playlist', onSelect: () => void desktopBridge.playlistAddNext([toPlaylistItem(m)]).then(() => showToast(tr('menus.addedNext'))).catch((e) => showToast(errorMessage(e))) });
      if (open) entries.push({ label: tr('ms.viewDetail'), icon: 'info', onSelect: open });
      entries.push({ type: 'sep' });
      entries.push({ label: item.played ? tr('ms.markUnplayed') : tr('ms.markPlayed'), icon: item.played ? 'eye-off' : 'circle-check', onSelect: () => setPlayed(item, !item.played) });
      entries.push({ label: item.favorite ? tr('detail.unfavorite') : tr('detail.favorite'), icon: item.favorite ? 'heart-minus' : 'heart-plus', onSelect: () => setFavorite(item, !item.favorite) });
      if (m) {
        entries.push({ type: 'sep' });
        entries.push({ label: tr('detail.mediaInfo'), icon: 'info', onSelect: () => openMediaInfo({ title: item.name, serverId: item.serverId, path: playablePath(m), display: m.path }) });
        entries.push({ label: tr('servers.speedTest'), icon: 'gauge', onSelect: () => openSpeedTest({ serverId: item.serverId, path: playablePath(m), isFile: true, label: item.name }) });
        if (canDownload(msKey(item), app.servers)) entries.push(...downloads.itemEntries(msKey(item), () => requestFromMS(item)));
      }
      return entries;
    },
    [play, setPlayed, setFavorite, openMediaInfo, openSpeedTest, tr, downloads, app.servers],
  );

  return { play, setFavorite, setPlayed, menu };
}

/* ---------- Formatting ---------- */

export function fmtClock(sec: number): string {
  const s = Math.max(0, Math.round(sec));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const r = s % 60;
  return h > 0 ? `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}:${String(r).padStart(2, '0')}` : `${String(m).padStart(2, '0')}:${String(r).padStart(2, '0')}`;
}

export function fmtRuntime(sec?: number): string {
  if (!sec) return '';
  const h = Math.floor(sec / 3600);
  const m = Math.round((sec % 3600) / 60);
  return h > 0 ? t('time.hrMin', { h, m }) : t('time.minOnly', { m });
}

/** The line under an item's name: an episode's label and title, else the year. */
export function msSubtitle(item: MSItem): string {
  if (item.type === 'Episode') return [item.episodeLabel, item.seriesName ? item.name : ''].filter(Boolean).join(' ');
  if (item.type === 'Series' && item.year) return item.status === 'Continuing' ? t('ms.yearContinuing', { year: item.year }) : String(item.year);
  return item.year ? String(item.year) : '';
}

/** The title of a card: an episode shows its series. */
export function msTitle(item: MSItem): string {
  return item.type === 'Episode' && item.seriesName ? item.seriesName : item.name;
}
