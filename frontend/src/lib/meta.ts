import { useEffect, useMemo, useReducer, useState } from 'react';
import { desktopBridge, isMyGoDesktop, notWindows, onDesktopEvent } from './bridge';
import { shouldAsk } from './metaMiss';
import { prettyTitle } from './servers';
import type { ItemDetail, MediaItem, MetaView, NfoStatus, ScrapeStatus } from '../types/app';

/*
 * Scraped matches (TMDB) of files on the user's own shares, kept here for
 * every page: a card asks for its file, requests are batched, the answers
 * and later matches (myplayergo:meta) re-render whoever shows that file.
 */

const known = new Map<string, MetaView | null>();
const pending = new Map<string, string>();
/** When each file was last asked for. */
const askedAt = new Map<string, number>();
const keyListeners = new Map<string, Set<() => void>>();
const globalListeners = new Set<() => void>();
let flushTimer = 0;
let subscribed = false;

function subscribeKey(key: string, fn: () => void): () => void {
  let set = keyListeners.get(key);
  if (!set) {
    set = new Set();
    keyListeners.set(key, set);
  }
  set.add(fn);
  return () => {
    set!.delete(fn);
    if (set!.size === 0) keyListeners.delete(key);
  };
}

function emitKeys(keys: Iterable<string>) {
  const notified = new Set<() => void>();
  for (const k of keys) {
    const set = keyListeners.get(k);
    if (!set) continue;
    for (const f of set) {
      if (!notified.has(f)) {
        notified.add(f);
        f();
      }
    }
  }
}

function emitKey(key: string) {
  const set = keyListeners.get(key);
  if (set) set.forEach((f) => f());
}

function emitAll() {
  const notified = new Set<() => void>();
  for (const f of globalListeners) {
    notified.add(f);
    f();
  }
  for (const set of keyListeners.values()) {
    for (const f of set) {
      if (!notified.has(f)) {
        notified.add(f);
        f();
      }
    }
  }
}

function subscribe() {
  if (subscribed || !isMyGoDesktop()) return;
  subscribed = true;
  onDesktopEvent<{ key: string; meta: MetaView | null }>('myplayergo:meta', (c) => {
    known.set(c.key, c.meta ?? null);
    emitKey(c.key);
  });
}

function flush() {
  if (flushTimer) {
    window.clearTimeout(flushTimer);
    flushTimer = 0;
  }
  if (!pending.size) return;
  const reqs = [...pending].map(([key, name]) => ({ key, name }));
  pending.clear();
  void desktopBridge
    .metaLookup(reqs)
    .then((res) => {
      const changed: string[] = [];
      for (const r of reqs) {
        const next = res[r.key] ?? null;
        if (!known.has(r.key) || res[r.key]) {
          known.set(r.key, next);
          changed.push(r.key);
        }
      }
      if (changed.length) emitKeys(changed);
    })
    .catch(() => {});
}

/** The key of a file: its server and path. */
export function metaKey(item: Pick<MediaItem, 'serverId' | 'path'>): string {
  return `${item.serverId}|${item.path}`;
}

/** The pictures the player shows (Go: vfs.IsImageFile); JPEG XR on Windows only. */
export const IMAGE = new RegExp(`\\.(jpe?g|jfif|png|webp|avif|heic|heif|hif|jxl|gif|bmp|tiff?|psd|exr|hdr|tga|dds|jp2|qoi${notWindows() ? '' : '|jxr|wdp|hdp'})$`, 'i');

/** Whether a file is scraped (files on shares, WebDAV or this PC, not
 * media-server items or URL streams). */
export function scrapable(item: MediaItem): boolean {
  if (!item.isRealFile || item.remoteId || !item.path) return false;
  // Films and episodes only: a song or a picture is never matched against TMDB.
  if (item.kind === 'image' || IMAGE.test(item.path.split('?')[0])) return false;
  if (item.kind === 'music' || /\.(mp3|flac|m4a|aac|alac|wav|aiff?|ape|ogg|oga|opus|wma|dsf|dff|wv)$/i.test(item.path.split('?')[0])) return false;
  return !/^https?:/i.test(item.path) || /\/stream\/webdav\//.test(item.streamUrl ?? '');
}

/** The file name of a path (a URL's last segment, decoded). */
export function fileName(p: string): string {
  const n = p.split('?')[0].split(/[\\/]/).pop() || p;
  try {
    return /^https?:/i.test(p) ? decodeURIComponent(n) : n;
  } catch {
    return n;
  }
}

/* Whether matched files show their scraped title (设置 › 刮削 › 显示刮削后的片名). */
let showScraped = true;

/** Follows the setting; every card showing a match re-renders. */
export function setShowScrapedTitle(on: boolean) {
  if (on === showScraped) return;
  showScraped = on;
  // New objects, so memoized cards (useMemo on the match) lay it over again.
  for (const [k, v] of known) if (v) known.set(k, { ...v });
  emitAll();
}

/** Whether matched files show their scraped title. */
export function showsScrapedTitle(): boolean {
  return showScraped;
}

/** What a file is called by itself: its tidied name, or with 显示刮削后的片名
 * off its whole name, extension and tags included. What a media server
 * lists keeps the title it has there. */
export function ownTitle(item: MediaItem): string {
  if (showScraped || !scrapable(item)) return item.title;
  return fileName(item.path.replace(/[\\/]+$/, '')) || item.title;
}

/** The whole name of the file the player shows with 显示刮削后的片名 off, ''
 * for what isn't a file on a share or this computer. */
export function playedFileName(path: string, serverId: string): string {
  if (showScraped || !path) return '';
  const file = /^([a-z]:[\\/]|\\\\|(smb|nfs|sftp|ftps?):\/\/)/i.test(path) || /^https?:\/\/[^?]+$/i.test(path) || (path.startsWith('/') && (!serverId || serverId === 'local'));
  return file ? fileName(path.replace(/[\\/]+$/, '')) : '';
}

/** The title a file is played under (the history keeps it): the tidied one, whatever the cards show. */
export function playTitle(item: MediaItem): string {
  if (!showScraped && scrapable(item)) return prettyTitle(item.title);
  return item.episodeLabel ? `${item.originalTitle || item.title} ${item.episodeLabel}` : item.title;
}

function ask(item: MediaItem, immediate = false) {
  const key = metaKey(item);
  const now = Date.now();
  if (pending.has(key) || !shouldAsk(known.get(key), askedAt.get(key), now)) return;
  subscribe();
  askedAt.set(key, now);
  pending.set(key, fileName(item.path));
  if (immediate) {
    flush();
  } else if (!flushTimer) {
    flushTimer = window.setTimeout(flush, 40);
  }
}

/** The match of a file, or null (none yet). */
export function useMeta(item: MediaItem | null | undefined, opts?: { immediate?: boolean }): MetaView | null {
  const [, force] = useReducer((x: number) => x + 1, 0);
  const ok = Boolean(item && isMyGoDesktop() && scrapable(item));
  const key = ok && item ? metaKey(item) : '';
  const immediate = Boolean(opts?.immediate);
  useEffect(() => {
    if (!key) return undefined;
    globalListeners.add(force);
    const offKey = subscribeKey(key, force);
    return () => {
      globalListeners.delete(force);
      offKey();
    };
  }, [key]);
  useEffect(() => {
    if (ok && item) ask(item, immediate);
  }, [ok, item, immediate]);
  return key ? known.get(key) ?? null : null;
}

/** The matches of several files at once (the home page's hero picks among
 * them); asks for the ones not known yet, like the cards do. */
export function useMetaList(items: MediaItem[]): (MetaView | null)[] {
  const [, force] = useReducer((x: number) => x + 1, 0);
  const desk = isMyGoDesktop();
  const keysSig = useMemo(() => (desk ? items.filter(scrapable).map(metaKey).join('\n') : ''), [desk, items]);
  useEffect(() => {
    if (!keysSig) return undefined;
    const keys = keysSig.split('\n');
    globalListeners.add(force);
    const offs = keys.map((k) => subscribeKey(k, force));
    return () => {
      globalListeners.delete(force);
      offs.forEach((off) => off());
    };
  }, [keysSig]);
  useEffect(() => {
    if (desk) for (const it of items) if (scrapable(it)) ask(it);
  }, [desk, items]);
  return items.map((it) => (desk && scrapable(it) ? known.get(metaKey(it)) ?? null : null));
}

/** Finds up to max files with a cached backdrop, of different works, among
 * items (in order); their matches are then known. Nothing is scraped. */
export async function findBackdrops(items: MediaItem[], max: number): Promise<void> {
  if (!isMyGoDesktop()) return;
  subscribe();
  const keys = items.filter(scrapable).map(metaKey);
  if (!keys.length) return;
  const res = (await desktopBridge.metaBackdrops(keys, max)) ?? {};
  const entries = Object.entries(res);
  for (const [k, m] of entries) known.set(k, m);
  if (entries.length) emitKeys(entries.map(([k]) => k));
}

/** Whether a match is one episode. Season 0 (or none sent) is the specials. */
export const isEpisodeMeta = (m: MetaView) => m.kind === 'tv' && Boolean(m.episode);

/** A file with its match laid over it: artwork, title, year. The file's own
 * artwork (a poster next to it, a server's) stays first. With 显示刮削后的片名
 * off the file keeps its own name. */
export function withMeta(item: MediaItem, m: MetaView | null): MediaItem {
  const own = ownTitle(item);
  if (!m) return own === item.title ? item : { ...item, title: own, originalTitle: own };
  const ep = isEpisodeMeta(m) ? `S${String(m.season ?? 0).padStart(2, '0')}E${String(m.episode).padStart(2, '0')}` : '';
  return {
    ...item,
    title: (showScraped && m.title) || own,
    originalTitle: showScraped ? m.originalTitle || item.originalTitle : own,
    year: m.year || item.year,
    kind: m.kind === 'tv' ? 'series' : item.kind,
    episodeLabel: ep || item.episodeLabel,
    posterUrl: item.posterUrl || m.posterUrl,
    backdropUrl: item.backdropUrl || m.stillUrl || m.backdropUrl,
    logoUrl: item.logoUrl || m.logoUrl,
  };
}

/** A card's item with its match. */
export function useMetaItem(item: MediaItem): MediaItem {
  const m = useMeta(item);
  const scraped = showScraped;
  // eslint-disable-next-line react-hooks/exhaustive-deps
  return useMemo(() => withMeta(item, m), [item, m, scraped]);
}

/** Forgets the files found without a match (a key was just set; those
 * with only a poster of their own included), or
 * everything (the cache was cleared), so they are asked again. */
export function resetMetaMisses(all = false) {
  for (const [k, v] of known) if (all || v === null || v.source === 'local') known.delete(k);
  emitAll();
}

/** The match known for a file right now (no request), or null. */
export function metaOf(item: Pick<MediaItem, 'serverId' | 'path'>): MetaView | null {
  return known.get(metaKey(item)) ?? null;
}

/** Records a change made here (a match picked, one cleared). */
export function setMeta(key: string, m: MetaView | null) {
  known.set(key, m);
  emitKey(key);
}

/* ---------- The match picker ---------- */

let pickerItem: MediaItem | null = null;
let pickerCustom = false;
const pickerListeners = new Set<() => void>();

/** Opens 修正匹配 for a file; custom opens straight on 自定义信息. */
export function openMatchPicker(item: MediaItem, opts?: { custom?: boolean }) {
  pickerItem = item;
  pickerCustom = Boolean(opts?.custom);
  pickerListeners.forEach((f) => f());
}

export function closeMatchPicker() {
  pickerItem = null;
  pickerCustom = false;
  pickerListeners.forEach((f) => f());
}

export function useMatchPicker(): MediaItem | null {
  const [, force] = useReducer((x: number) => x + 1, 0);
  useEffect(() => {
    pickerListeners.add(force);
    return () => {
      pickerListeners.delete(force);
    };
  }, []);
  return pickerItem;
}

/** Whether the picker was opened on 自定义信息. */
export function matchPickerWantsCustom(): boolean {
  return pickerCustom;
}

/* ---------- Re-scraping ---------- */

/** Matches files again (重新刮削); their user-edited data stays. Resolves to how many were queued. */
export function rescrapeItems(items: MediaItem[]): Promise<number> {
  const reqs = items.filter(scrapable).map((it) => ({ key: metaKey(it), name: fileName(it.path) }));
  if (!reqs.length) return Promise.resolve(0);
  subscribe();
  return desktopBridge.metaRescrape(reqs);
}

/** Drops a file's match, the user's own data included, and matches it
 * again automatically (恢复自动匹配). */
export function resetMatch(item: MediaItem): Promise<void> {
  const key = metaKey(item);
  subscribe();
  setMeta(key, null);
  return desktopBridge.metaReset(key, fileName(item.path));
}

/** Takes a file's match away; it stays unmatched until the user matches it. */
export function cancelMatch(item: MediaItem): Promise<void> {
  const key = metaKey(item);
  subscribe();
  return desktopBridge.metaCancel(key).then(() => setMeta(key, null));
}

/* ---------- The scraping queue's progress ---------- */

const IDLE: ScrapeStatus = { running: false, total: 0, done: 0, matched: 0, unmatched: 0, failed: 0, current: '' };
let scrapeStatus: ScrapeStatus = IDLE;
let scrapeSubscribed = false;
const scrapeListeners = new Set<(s: ScrapeStatus) => void>();

function subscribeScrape() {
  if (scrapeSubscribed || !isMyGoDesktop()) return;
  scrapeSubscribed = true;
  onDesktopEvent<ScrapeStatus>('myplayergo:scrape', (s) => {
    scrapeStatus = s ?? IDLE;
    scrapeListeners.forEach((f) => f(scrapeStatus));
  });
  void desktopBridge
    .metaScrapeStatus()
    .then((s) => {
      scrapeStatus = s ?? IDLE;
      scrapeListeners.forEach((f) => f(scrapeStatus));
    })
    .catch(() => {});
}

/** The scraping queue's live progress (total, done, matched, the file being matched). */
export function useScrapeStatus(): ScrapeStatus {
  const [s, setS] = useState(scrapeStatus);
  useEffect(() => {
    subscribeScrape();
    scrapeListeners.add(setS);
    setS(scrapeStatus);
    return () => {
      scrapeListeners.delete(setS);
    };
  }, []);
  return s;
}

/** How far the films' own files are (存到影片旁), null until it is known. */
export function useNfoStatus(): NfoStatus | null {
  const [s, setS] = useState<NfoStatus | null>(null);
  useEffect(() => {
    if (!isMyGoDesktop()) return undefined;
    const off = onDesktopEvent<NfoStatus>('myplayergo:nfo', setS);
    void desktopBridge
      .nfoStatus()
      .then((now) => setS((s) => s ?? now))
      .catch(() => {});
    return off;
  }, []);
  return s;
}

/** A match in the shape the detail page reads (as a media server's).
 * fileTitle: the file's own title, shown instead of the scraped one when
 * 显示刮削后的片名 is off. */
export function metaToDetail(m: MetaView, fileTitle?: string): ItemDetail {
  const ep = isEpisodeMeta(m);
  const own = !showScraped && fileTitle ? fileTitle : '';
  return {
    id: String(m.id),
    type: m.kind === 'tv' ? (ep ? 'Episode' : 'Series') : 'Movie',
    name: own || (ep && m.episodeTitle ? m.episodeTitle : m.title),
    seriesName: ep && !own ? m.title : undefined,
    episodeLabel: ep ? `S${String(m.season ?? 0).padStart(2, '0')}E${String(m.episode).padStart(2, '0')}` : undefined,
    originalTitle: own ? '' : m.originalTitle,
    overview: (ep && m.episodeOverview) || m.overview,
    tagline: m.tagline,
    genres: m.genres,
    tags: m.tags,
    studios: m.studios,
    premiereDate: m.releaseDate || undefined,
    year: m.year,
    runtimeSec: m.runtimeMin * 60,
    rating: m.rating,
    officialRating: m.officialRating ?? '',
    posterUrl: m.posterUrl,
    backdropUrl: m.backdropUrl,
    logoUrl: m.logoUrl,
    people: m.cast.map((p) => ({ name: p.name, role: p.role, type: 'Actor', imageUrl: p.imageUrl })),
    played: false,
    positionSec: 0,
  };
}