import { useWindowFocused } from '../lib/ticker';
import React, { Suspense, useEffect, useLayoutEffect, useMemo, useReducer, useRef, useState } from 'react';
import { useApp } from '../context/AppStore';
import { onForget, takePlace, toPlace, useChanged, type Place } from '../lib/pages';
import { desktopBridge, modKbd } from '../lib/bridge';
import { Glyph, Icon, type IconName } from '../components/icons/Icon';
import { PosterCard, WideCard } from '../components/MediaCard';
import { MediaDetail } from '../components/MediaDetail';
import { BackdropPosterFallback, PosterArt } from '../components/PosterArt';
import { libraryTypeIcon } from '../lib/libraryIcons';

const LibraryShowCard = React.lazy(() => import('../components/LocalLibraryShowCard'));
const LocalLibraryShowPage = React.lazy(() => import('../components/LocalLibraryShowPage'));
import { Button, IconButton } from '../components/ui/Primitives';
import { useContextMenu } from '../components/ui/ContextMenu';
import { PosterFlow, SectionHead, Shelf } from '../components/Shelf';
import { AccountAvatar } from '../components/Avatar';
import { ServerLogo } from '../components/ServerLogo';
import { MSStack } from '../components/ms/msCore';
import { MSHero, MSRow, renderMSRoute } from '../components/ms/MSPages';
import { MSLibraryCard, MSPosterCard, MSThumbCard } from '../components/ms/MSCards';
import { useMSHomes } from '../lib/msHome';
import { formatDuration } from '../data/mockData';
import { isMediaServerProtocol, prettyTitle, serverType } from '../lib/servers';
import { findBackdrops, metaKey, metaOf, metaToDetail, playedFileName, useMetaList, withMeta } from '../lib/meta';
import { HERO_MAX, heroFiles, notFirst, pickHero, playedTimes, shuffled, stillThere } from '../lib/heroPicks';
import { openLocalDetail } from '../lib/detail';
import { registerFolderItems } from '../lib/queue';
import { workKey } from '../lib/workKey';
import { profileNameLabel, t, useT, type MessageKey } from '../i18n';
import { nameLibraries } from '../lib/libraryNames';
import { useFullBackdrop } from '../lib/backdrop';
import { useFolderCover } from '../lib/folderCover';
import { serverArt } from '../lib/historyArt';
import { useLogo } from '../lib/logo';
import { resumeSec, watchProgress } from '../lib/resume';
import { shelfUnits, type ShelfShow, type ShelfUnit } from '../lib/shelf';
import { FolderShowPage, ShowFolder, useShowMeta } from '../components/FolderShow';
import { useWatched } from '../components/LocalSeries';
import type { DirEntry, HistoryEntry, HomeStyle, ItemDetail, LocalLibraryCard, LocalLibraryHomeEntry, LocalLibraryHomePayload, MainNavId, MediaItem, MetaView, MSHome, MSItem } from '../types/app';

const THEMES: MediaItem['posterTheme'][] = [
  { base: '#121820', mid: '#2c465d', accent: '#7ea8be', highlight: '#e6eff4', motif: 'wave' },
  { base: '#171514', mid: '#4d2b18', accent: '#d97736', highlight: '#f7c58a', motif: 'beam' },
  { base: '#121826', mid: '#2d3b66', accent: '#d66d75', highlight: '#f7d8b5', motif: 'prism' },
  { base: '#0d1514', mid: '#1b3835', accent: '#4ea38e', highlight: '#c8ebe0', motif: 'grid' },
];

/** A library item for a history entry whose file is not in the scanned library. */
export function mediaFromHistory(h: HistoryEntry): MediaItem {
  let hash = 0;
  for (const ch of h.path) hash = (hash * 31 + ch.charCodeAt(0)) | 0;
  const clean = prettyTitle(h.title);
  return {
    id: h.mediaId,
    title: clean,
    originalTitle: clean,
    year: 0,
    kind: 'movie',
    durationSec: h.durationSec,
    progress: h.durationSec > 0 ? h.positionSec / h.durationSec : 0,
    resolution: /2160|4k|uhd/i.test(h.path) ? '4K' : '1080P',
    hdrFormat: h.hdrFormat,
    container: h.container,
    videoCodec: '',
    audioCodec: '',
    fileSize: '',
    bitrateMbps: 0,
    maxCll: 0,
    maxFall: 0,
    gamut: 'Rec.709',
    hasBlurayMenu: h.container === 'BDMV' || h.container === 'ISO',
    serverId: h.serverId,
    path: h.path,
    streamUrl: h.path,
    isRealFile: h.isRealFile,
    posterTheme: THEMES[Math.abs(hash) % THEMES.length],
    audioTracks: [],
    subtitleTracks: [],
    chapters: [],
    sampleDialogue: { main: '', secondary: '', assSign: '' },
  };
}

export const HOME_STYLES: { id: HomeStyle; readonly label: string; icon: IconName }[] = [
  { id: 'welcome', get label() { return t('home.styles.welcome'); }, icon: 'sparkles' },
  { id: 'library', get label() { return t('home.styles.library'); }, icon: 'library' },
  { id: 'media', get label() { return t('home.styles.media'); }, icon: 'tv' },
];

const ActionCard: React.FC<{ icon: IconName; hue: string; title: string; text: string; onClick: () => void; index: number; kbd?: string }> = ({ icon, hue, title, text, onClick, index, kbd }) => (
  <button
    type="button"
    onClick={onClick}
    data-kubai-trigger
    className="action-card anim-item group flex flex-col items-start gap-4 rounded-[18px] p-5 text-left"
    style={{ '--i': index, '--hue': hue } as React.CSSProperties}
  >
    <span className="flex h-14 w-14 items-center justify-center rounded-full" style={{ background: `${hue}1c`, color: hue }}>
      <Icon name={icon} level="hero" size={30} />
    </span>
    <span>
      <span className="t-base flex items-center gap-2 font-semibold">
        {title}
        {kbd && (
          <span className="tip-kbd" style={{ background: 'var(--ctl-base)', color: 'var(--ink-3)' }}>
            {kbd}
          </span>
        )}
      </span>
      <span className="t-xs mt-1 block" style={{ color: 'var(--ink-3)' }}>
        {text}
      </span>
    </span>
  </button>
);

/* ---------- Shared: what the user's own folders hold ---------- */

interface Library {
  key: string;
  name: string;
  serverId: string;
  shortcutId?: string;
  path: string;
  items: MediaItem[];
  /** The same as the shelf shows them: a show is one. */
  units: ShelfUnit[];
}

function useLibraries(): Library[] {
  const { media, servers, shortcuts } = useApp();
  return useMemo(() => {
    const seen = new Map<string, Library>();
    for (const m of media) {
      const srv = servers.find((s) => s.id === m.serverId);
      // Media-server libraries are shown by the media pages.
      if (isMediaServerProtocol(srv?.protocol)) continue;
      const key = `${m.serverId}|${m.libraryPath ?? m.shortcutId ?? ''}`;
      let l = seen.get(key);
      if (!l) {
        // A folder shortcut's items without a library of their own are its library.
        const sc = m.shortcutId ? shortcuts.find((x) => x.id === m.shortcutId) : undefined;
        l = { key, name: m.library || sc?.name || srv?.name || t('common.library'), serverId: m.serverId, shortcutId: m.shortcutId, path: m.libraryPath ?? sc?.path ?? '/', items: [], units: [] };
        seen.set(key, l);
      }
      l.items.push(m);
    }
    for (const l of seen.values()) {
      l.items.sort((a, b) => (b.modTime ?? 0) - (a.modTime ?? 0));
      l.units = shelfUnits(l.items);
    }
    return nameLibraries(
      [...seen.values()],
      (id) => servers.find((x) => x.id === id)?.name ?? '',
      (name, where) => t('home.libraryWhere', { name, where }),
    );
  }, [media, servers, shortcuts]);
}

/** Unfinished films from this PC's history (not media-server items, whose
 * resume points come from the server). */
function useContinue(skipMediaServers: boolean) {
  const { media, history, servers, gatewayBase } = useApp();
  return useMemo(() => {
    const byPath = new Map(media.map((m) => [m.path, m]));
    const out: { item: MediaItem; remaining: number; fromHistory: HistoryEntry | null }[] = [];
    for (const h of history) {
      if (h.durationSec <= 0 || h.positionSec / h.durationSec < 0.02 || h.positionSec / h.durationSec > 0.95) continue;
      if (skipMediaServers) {
        if (isMediaServerProtocol(servers.find((s) => s.id === h.serverId)?.protocol)) continue;
      }
      const m = byPath.get(h.path) ?? media.find((x) => x.id === h.mediaId);
      const item = m ? { ...m, progress: h.positionSec / h.durationSec } : { ...mediaFromHistory(h), artTries: serverArt(h, servers, gatewayBase) };
      out.push({ item, remaining: Math.round(h.durationSec - h.positionSec), fromHistory: m ? null : h });
      if (out.length >= 12) break;
    }
    return out;
  }, [media, history, servers, gatewayBase, skipMediaServers]);
}

function browseTarget(l: { serverId: string; shortcutId?: string; path: string }): MainNavId {
  return (l.shortcutId ? `shortcut:${l.shortcutId}` : `browse:${l.serverId}:${encodeURIComponent(l.path)}`) as MainNavId;
}

/** A few picks that stay the same through the day. */
function dailyPicks<T>(items: T[], n: number): T[] {
  const day = Math.floor(Date.now() / 86_400_000);
  const scored = items.map((x, i) => ({ x, s: Math.sin((i + 1) * 12.9898 + day * 78.233) }));
  return scored.sort((a, b) => a.s - b.s).slice(0, n).map((v) => v.x);
}

/* ---------- 片库: the user's own shelves ---------- */

const HERO_MS = 8000;

/** A slide's picture, at full size once it is on (or next). */
const HeroArt: React.FC<{ item: MediaItem; near: boolean; scraped: boolean }> = ({ item, near, scraped }) => {
  const src = useFullBackdrop(item.backdropUrl, near && scraped ? metaKey(item) : undefined);
  return src ? <img src={src} alt="" draggable={false} className="h-full w-full object-cover" /> : <PosterArt media={item} aspect="wide" bare className="h-full w-full" />;
};

/** The hero's picks of this run, by library ('' for all of them): the same
 * until the app starts again. */
const heroRuns = new Map<string, { ids: string[]; ready: boolean; done: Promise<void> }>();
onForget(() => heroRuns.clear());

const HERO_FIRST = 'myplayergo.hero-first';

function heroFirsts(): Record<string, string> {
  try {
    return (JSON.parse(localStorage.getItem(HERO_FIRST) ?? '{}') as Record<string, string>) ?? {};
  } catch {
    return {};
  }
}

/** Which work a file is of, '' without a backdrop. */
function heroWork(m: MediaItem): string {
  const meta = metaOf(m);
  if (!m.backdropUrl && !meta?.backdropUrl && !meta?.stillUrl) return '';
  return (meta && workKey(meta)) || m.id;
}

async function findHero(library: string, units: ShelfUnit[], history: HistoryEntry[], watched: (m: MediaItem) => number): Promise<string[]> {
  const played = playedTimes(history);
  const all = shuffled(units).map((u) => heroFiles(u, played, watched));
  let picks: MediaItem[] = [];
  // A few hundred nearly always hold enough; else the whole library is asked for.
  for (const n of [300, all.length]) {
    const some = all.slice(0, n);
    await findBackdrops(some.flat(), HERO_MAX).catch(() => {});
    picks = pickHero(some, heroWork);
    if (picks.length >= HERO_MAX || n >= all.length) break;
  }
  return notFirst(picks, heroWork, heroFirsts()[library] ?? '').map((m) => m.id);
}

/** The hero's items: works with a backdrop picked at random from the whole
 * library, filled up with the newest ones (matched only now, say). */
function useHero(library: string, shown: Library[]): { items: MediaItem[]; metas: Record<string, MetaView> } {
  const { history, settings } = useApp();
  const [, force] = useReducer((x: number) => x + 1, 0);
  const files = useMemo(() => shown.flatMap((l) => l.items), [shown]);
  const watched = useWatched();
  const now = useRef({ history, watched });
  now.current = { history, watched };
  useEffect(() => {
    if (!files.length || heroRuns.get(library)?.ready) return;
    let run = heroRuns.get(library);
    if (!run) {
      const r = { ids: [] as string[], ready: false, done: Promise.resolve() };
      r.done = findHero(library, shown.flatMap((l) => l.units), now.current.history, now.current.watched).then((ids) => {
        r.ids = ids;
        r.ready = true;
      });
      heroRuns.set(library, (run = r));
    }
    void run.done.then(force);
  }, [library, files, shown]);
  const run = heroRuns.get(library);
  const ready = Boolean(run?.ready);
  const picks = useMemo(() => {
    if (!ready || !run) return [];
    const picked = stillThere(run.ids, files);
    // The newest ones only while there are too few.
    return picked.length >= HERO_MAX ? picked : [...picked, ...[...files].sort((a, b) => (b.modTime ?? 0) - (a.modTime ?? 0)).slice(0, 48)];
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [files, library, ready]);
  // A show goes on with what is watched meanwhile, once the next episode's match is known.
  const shows = useMemo(() => new Map(shown.flatMap((l) => l.units.flatMap((u) => (u.show ? u.show.episodes.map((e) => [e.id, u] as const) : [])))), [shown]);
  const nexts = useMemo(() => {
    const played = playedTimes(history);
    return picks.map((m) => {
      const u = shows.get(m.id);
      return u ? heroFiles(u, played, watched)[0] : m;
    });
  }, [picks, shows, history, watched]);
  useMetaList(nexts);
  const chosen = nexts.map((m, i) => (heroWork(m) ? m : picks[i]));
  const chosenKey = chosen.map((m) => m.id).join('\n');
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const candidates = useMemo(() => chosen, [chosenKey, files]);
  const candMetas = useMetaList(candidates);
  const metaSig = candMetas.map((m) => (m ? `${m.source}${m.id}${m.title}` : '')).join(',');
  const hero = useMemo(() => {
    const items: MediaItem[] = [];
    const metas: Record<string, MetaView> = {};
    const seen = new Set<string>();
    candidates.forEach((raw, i) => {
      const m = candMetas[i];
      // The show's backdrop rather than the episode's still: it fills the window.
      const it = withMeta(m?.backdropUrl && !raw.backdropUrl ? { ...raw, backdropUrl: m.backdropUrl } : raw, m);
      if (!it.backdropUrl || items.length >= HERO_MAX) return;
      const show = (m && workKey(m)) || raw.id;
      if (seen.has(show)) return;
      seen.add(show);
      items.push(it);
      if (m) metas[it.id] = m;
    });
    return { items, metas };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [candidates, metaSig, settings.showScrapedTitle]);
  // Until this library's picks are there, those of the one before stay.
  const last = useRef(NO_HERO);
  const out = ready ? hero : files.length ? last.current : NO_HERO;
  useEffect(() => {
    last.current = out;
    if (!ready || !run || !out.items.length) return;
    for (const m of out.items) if (!run.ids.includes(m.id) && !(shows.has(m.id) && run.ids.some((id) => shows.get(id) === shows.get(m.id)))) run.ids.push(m.id);
    try {
      localStorage.setItem(HERO_FIRST, JSON.stringify({ ...heroFirsts(), [library]: heroWork(out.items[0]) }));
    } catch {
      /* storage unavailable */
    }
  }, [out, ready, run, library, shows]);
  return out;
}

const NO_HERO: { items: MediaItem[]; metas: Record<string, MetaView> } = { items: [], metas: {} };

/** Films with real backdrops, crossfading, with a library switcher. */
const LibraryHero: React.FC<{ items: MediaItem[]; metas?: Record<string, MetaView>; libraries: { key: string; name: string }[]; library: string; onLibrary: (k: string) => void; onOpen: (m: MediaItem) => void }> = ({ items, metas = {}, libraries, library, onLibrary, onOpen }) => {
  const tr = useT();
  const { playItem, isDesktop, history } = useApp();
  const [index, setIndex] = useState(0);
  const [hovered, setPaused] = useState(false);
  // Behind another window (the player) it holds still: turning costs the
  // GPU a frame at every refresh, for nobody.
  const paused = !useWindowFocused() || hovered;
  const [details, setDetails] = useState<Record<string, ItemDetail>>({});
  const item = items[index % Math.max(1, items.length)];
  useChanged(() => setIndex(0), [items[0]?.id, items.length]);
  useEffect(() => {
    if (paused || items.length < 2) return;
    const t = window.setTimeout(() => setIndex((i) => (i + 1) % items.length), HERO_MS);
    return () => window.clearTimeout(t);
  }, [index, paused, items.length]);
  useEffect(() => {
    if (!isDesktop) return;
    for (const m of [item, items[(index + 1) % items.length]]) {
      if (!m?.remoteId || details[m.id]) continue;
      void desktopBridge
        .mediaServerDetail(m.serverId, m.remoteId)
        .then((d) => setDetails((cur) => ({ ...cur, [m.id]: d })))
        .catch(() => {});
    }
  }, [item, index, items, isDesktop, details]);
  const scraped = item ? metas[item.id] : undefined;
  const d: ItemDetail | undefined = (item && details[item.id]) ?? (scraped ? metaToDetail(scraped, items[index % Math.max(1, items.length)]?.title) : undefined);
  const [logo, logoFailed] = useLogo(d?.logoUrl || item?.logoUrl);
  if (!item) return null;
  const at = watchProgress(item, history);
  const progress = at > 0.02 && at < 0.95 ? at : 0;
  const resumeAt = progress > 0 ? resumeSec(item, history) : 0;
  const step = (n: number) => setIndex((i) => (i + n + items.length) % items.length);
  // What a click on the picture opens: the film's page (a media server's
  // or a scraped one); without either it plays.
  const open = item.remoteId ? () => onOpen(item) : scraped ? () => openLocalDetail(item) : () => playItem(item);
  return (
    <section
      className="home-hero relative mx-5 overflow-hidden rounded-[22px]"
      onMouseEnter={() => setPaused(true)}
      onMouseLeave={() => setPaused(false)}
      onClick={(e) => {
        if ((e.target as HTMLElement).closest('button, a, input')) return;
        open();
      }}
    >
      {items.map((m, i) => (
        <div key={m.id} className="hero-slide absolute inset-0" data-on={i === index || undefined}>
          <HeroArt item={m} near={i === index || i === (index + 1) % items.length} scraped={Boolean(metas[m.id])} />
        </div>
      ))}
      <div className="detail-scrim absolute inset-0" />
      {items.length > 1 && (
        <>
          <span className="hero-arrow left-4">
            <IconButton glyph="chevron-left" label={tr('common.previous')} size="lg" className="detail-glass" onClick={() => step(-1)} />
          </span>
          <span className="hero-arrow right-4">
            <IconButton glyph="chevron-right" label={tr('common.next')} size="lg" className="detail-glass" onClick={() => step(1)} />
          </span>
        </>
      )}
      {libraries.length > 1 && (
        <div className="hero-libs absolute top-4 right-4 z-10 flex items-center gap-0.5 rounded-full p-1">
          {[{ key: '', name: tr('common.all') }, ...libraries].map((l) => (
            <button key={l.key} type="button" data-on={library === l.key || undefined} onClick={() => onLibrary(l.key)} className="hero-lib">
              {l.name}
            </button>
          ))}
        </div>
      )}
      <div className="relative flex flex-col justify-end px-8 pt-24 pb-7" style={{ height: 'min(56vh, 540px)', minHeight: 380 }}>
        <div key={item.id} className="hero-copy max-w-[600px]">
          {logo ? (
            <img src={logo} onError={logoFailed} alt={item.title} draggable={false} className="mb-3 max-h-[104px] max-w-[min(400px,80%)] object-contain object-left" style={{ filter: 'drop-shadow(0 4px 18px rgba(0,0,0,0.45))' }} />
          ) : (
            <h2 className="mb-2 text-[34px] leading-[1.12] font-semibold tracking-[-0.02em] text-white" style={{ textShadow: '0 4px 24px rgba(0,0,0,0.4)' }}>
              {item.originalTitle && item.kind === 'series' ? item.originalTitle : item.title}
            </h2>
          )}
          <div className="t-base flex flex-wrap gap-x-3 text-white/75">
            {item.episodeLabel && <span className="font-semibold text-white">{item.episodeLabel}</span>}
            {(d?.year || item.year) > 0 && <span>{d?.year || item.year}</span>}
            {d?.genres?.length ? <span>{d.genres.slice(0, 3).join(tr('common.listSep'))}</span> : null}
            {item.library && <span>{item.library}</span>}
          </div>
          {d?.overview && <p className="t-base mt-2 line-clamp-2 max-w-[560px] text-white/70">{d.overview}</p>}
          <div className="mt-5 flex items-center gap-2.5">
            <button type="button" className="resume-pill" onClick={() => playItem(item)}>
              {progress > 0 && <span className="resume-fill" style={{ transform: `scaleX(${progress})` }} />}
              <span className="relative flex items-center gap-2">
                <Icon name="play" size={17} still />
                {progress > 0 ? (resumeAt > 0 ? tr('detail.resumeAt', { time: formatDuration(resumeAt) }) : tr('menus.continuePlay')) : tr('common.play')}
              </span>
            </button>
            {item.remoteId ? (
              <IconButton icon="info" label={tr('home.detail')} size="lg" className="detail-glass" onClick={() => onOpen(item)} />
            ) : scraped ? (
              <IconButton icon="info" label={tr('home.detail')} size="lg" className="detail-glass" onClick={() => openLocalDetail(item)} />
            ) : null}
          </div>
        </div>
        {items.length > 1 && (
          <div className="mt-6 flex items-center gap-1.5">
            {items.map((m, i) => (
              <button key={m.id} type="button" aria-label={tr('home.heroSlide', { index: i + 1 })} onClick={() => setIndex(i)} className="hero-dot" data-on={i === index || undefined}>
                {i === index && !paused && <span className="hero-dot-fill" style={{ animationDuration: `${HERO_MS}ms` }} />}
              </button>
            ))}
          </div>
        )}
      </div>
    </section>
  );
};

const ContinueRow: React.FC<{ rows: ReturnType<typeof useContinue>; extra?: MSItem[] }> = ({ rows, extra = [] }) => {
  const tr = useT();
  const { playItem, playRawPath, removeHistory, setNav } = useApp();
  if (rows.length === 0 && extra.length === 0) return null;
  return (
    <section>
      <SectionHead
        title={tr('home.continueWatching')}
        action={
          <Button variant="ghost" size="sm" onClick={() => setNav('history')}>
            {tr('home.allHistory')}
            <Glyph name="chevron-right" size={13} />
          </Button>
        }
      />
      <Shelf>
        {extra.map((it, i) => (
          <div key={`ms-${it.serverId}-${it.id}`} className="w-[310px] shrink-0">
            <MSThumbCard item={it} index={i} />
          </div>
        ))}
        {rows.map(({ item, remaining, fromHistory }, i) => (
          <div key={item.id + i} className="w-[310px] shrink-0">
            <WideCard
              item={item}
              index={i + extra.length}
              remaining={remaining}
              onPlay={fromHistory ? () => void playRawPath(fromHistory.path, fromHistory.title) : () => playItem(item)}
              menuExtra={[{ label: tr('home.removeFromContinue'), icon: 'trash', onSelect: () => removeHistory(item.id) }]}
            />
          </div>
        ))}
      </Shelf>
    </section>
  );
};

/** A show's folder on a shelf. */
const ShelfShowCard: React.FC<{ show: ShelfShow; index: number; onOpenShow: (s: OpenShow) => void }> = ({ show, index, onOpenShow }) => {
  const { setNav } = useApp();
  const [ref, cover] = useFolderCover<HTMLDivElement>(show.src, show.path);
  const info = useMemo(() => ({ sample: show.episodes[0], ids: show.episodes.map((e) => e.id), season: show.season }), [show]);
  const meta = useShowMeta(info);
  const posterUrl = cover?.posterUrl;
  const entry = useMemo(() => ({ name: show.name, path: show.path, kind: 'folder' }) as DirEntry, [show]);
  const target = (show.src.kind === 'shortcut' ? `browse:sc~${show.src.id}:` : `browse:${show.src.id}:`) + encodeURIComponent(show.path);
  return (
    <div ref={ref}>
      <ShowFolder entry={entry} show={info} posterUrl={posterUrl} meta={meta} index={index} src={show.src} onOpenShow={() => onOpenShow({ show, posterUrl: posterUrl || meta?.posterUrl })} onOpen={() => setNav(target as MainNavId)} />
    </div>
  );
};

interface OpenShow {
  show: ShelfShow;
  posterUrl?: string;
}

/**
 * The home with a page of its own over it (a film of a media server, a
 * show): the page starts at the top, and closing it brings the home back
 * where it was scrolled to.
 */
const HomeStage: React.FC<{ page: React.ReactNode; children: React.ReactNode }> = ({ page, children }) => {
  const open = Boolean(page);
  const was = useRef(false);
  const at = useRef<Place | undefined>(undefined);
  // Read while the home is still the page: hiding it clamps the scroller.
  if (open && !was.current) at.current = takePlace();
  useLayoutEffect(() => {
    if (open === was.current) return;
    was.current = open;
    toPlace(open ? undefined : at.current);
  }, [open]);
  return (
    <>
      <div className={open ? 'hidden' : 'contents'}>{children}</div>
      {page}
    </>
  );
};

/** Lightweight home slices for ShowOnHome independent local media libraries. */
function useLocalHome(limit = 24): LocalLibraryHomePayload {
  const { libraries, libraryTick, isDesktop, media, favoriteIds, watchedIds, history, settings } = useApp();
  const [payload, setPayload] = useState<LocalLibraryHomePayload>({ libraries: [], hero: [] });
  const homeLibs = useMemo(() => libraries.filter((l) => l.showOnHome), [libraries]);
  const homeTickSig = useMemo(() => homeLibs.map((l) => `${l.id}:${libraryTick[l.id] ?? 0}`).join('|'), [homeLibs, libraryTick]);
  // Non-local media list changes only affect mock preview mode; ignore in desktop mode
  // so startup getCachedLibrary/scanAllSources never trigger redundant localLibraryHome RPCs.
  const mockMedia = isDesktop ? null : media;

  useEffect(() => {
    if (!homeLibs.length) {
      setPayload({ libraries: [], hero: [] });
      return;
    }
    if (!isDesktop) {
      const previewMedia = mockMedia ?? [];
      const libs: LocalLibraryHomeEntry[] = homeLibs.map((lib) => {
        const matched = previewMedia.filter((m) => {
          if (lib.type === 'movie') return m.kind === 'movie';
          if (lib.type === 'tv') return m.kind === 'series';
          if (lib.type === 'anime') return m.kind === 'anime';
          return true;
        });
        const items: LocalLibraryCard[] = matched.slice(0, limit).map((m) => ({
          kind: m.kind === 'series' || m.kind === 'anime' ? 'show' : 'movie',
          key: m.id,
          title: m.title,
          originalTitle: m.originalTitle,
          year: m.year,
          posterUrl: m.posterUrl,
          backdropUrl: m.backdropUrl,
          addedAt: m.modTime,
          matched: true,
          watched: watchedIds.has(m.id),
          favorite: favoriteIds.has(m.id),
          progress: m.progress,
          item: m,
          sample: m,
          episodeCount: m.kind === 'series' || m.kind === 'anime' ? 12 : undefined,
          watchedCount: watchedIds.has(m.id) ? 12 : 0,
          seasonCount: m.kind === 'series' || m.kind === 'anime' ? 1 : undefined,
          rootFolders: lib.folders.slice(0, 1),
        }));
        const cover = items.find((c) => c.backdropUrl)?.backdropUrl;
        const coverPoster = items.find((c) => c.posterUrl)?.posterUrl;
        return { library: lib, total: matched.length, totalFiles: matched.length, coverUrl: cover, coverPosterUrl: coverPoster, items };
      });
      const hero = libs
        .flatMap((l) => l.items.filter((c) => c.backdropUrl && (c.item || c.sample)).map((c) => ({ ...(c.item ?? c.sample)!, library: l.library.name, backdropUrl: c.backdropUrl })))
        .slice(0, HERO_MAX);
      setPayload({ libraries: libs, hero });
      return;
    }
    let alive = true;
    void desktopBridge
      .localLibraryHome(limit)
      .then((res) => {
        if (alive && res) setPayload({ libraries: res.libraries ?? [], hero: res.hero ?? [] });
      })
      .catch(() => {});
    return () => {
      alive = false;
    };
  }, [homeLibs, homeTickSig, isDesktop, mockMedia, favoriteIds, watchedIds, history, settings.showScrapedTitle, limit]);

  return payload;
}

function isLocalLibWide(hl: LocalLibraryHomeEntry): boolean {
  if (hl.library.viewMode === 'backdrop') return true;
  if (hl.library.viewMode === 'poster' || hl.library.viewMode === 'list' || hl.library.viewMode === 'folder') return false;
  return hl.library.type === 'vr';
}

interface OpenLocalShow {
  libraryId: string;
  card: LocalLibraryCard;
}

/** One independent local media library row on the Home page. */
const LocalLibRow: React.FC<{ entry: LocalLibraryHomeEntry; onOpenShow: (s: OpenLocalShow) => void; lines?: number }> = ({ entry, onOpenShow, lines = 4 }) => {
  const tr = useT();
  const { setNav, settings, playItem } = useApp();
  const wrap = Boolean(settings.homeWrap);
  const wide = isLocalLibWide(entry);
  if (!entry.items.length) return null;
  const renderCard = (c: LocalLibraryCard, i: number) =>
    c.kind === 'show' ? (
      <Suspense fallback={<div className={`skeleton ${wide ? 'aspect-video' : 'aspect-[2/3]'} rounded-[var(--radius-card)]`} />}>
        <LibraryShowCard libraryId={entry.library.id} card={c} index={Math.min(i, 10)} wide={wide} onOpen={() => onOpenShow({ libraryId: entry.library.id, card: c })} />
      </Suspense>
    ) : c.item ? (
      <PosterCard
        item={{
          ...c.item,
          posterUrl: c.posterUrl || c.item.posterUrl || (!wide ? c.backdropUrl || c.item.backdropUrl : ''),
          backdropUrl: c.backdropUrl || c.item.backdropUrl,
        }}
        index={Math.min(i, 10)}
        wide={wide}
        onOpen={c.parts && c.parts.length > 1 ? () => openLocalDetail(c.item!, c.parts) : undefined}
        onPlay={
          c.parts && c.parts.length > 1
            ? () => {
                const discItems = c.parts!.map((p) => ({
                  ...p.item,
                  title: `${c.title || c.item!.title} ${p.label}`,
                  posterUrl: c.posterUrl || p.item.posterUrl,
                  backdropUrl: c.backdropUrl || p.item.backdropUrl,
                }));
                registerFolderItems(discItems);
                playItem(discItems[Math.min(c.resumePart ?? 0, discItems.length - 1)]);
              }
            : undefined
        }
        subtitle={[c.parts && c.parts.length > 1 ? tr('detail.discs.count', { count: c.parts.length }) : null, c.releaseDate || c.year || null, c.rating ? `★ ${c.rating.toFixed(1)}` : null].filter(Boolean).join('\u2003')}
      />
    ) : null;
  return (
    <section key={`locallib:${entry.library.id}`}>
      <SectionHead
        title={entry.library.name}
        meta={tr('home.itemCount', { count: entry.total })}
        onMore={() => setNav(`library:${entry.library.id}`)}
      />
      {wrap ? (
        <PosterFlow count={entry.items.length} rows={lines} min={wide ? 260 : 150}>
          {(i) => <React.Fragment key={entry.items[i].key}>{renderCard(entry.items[i], i)}</React.Fragment>}
        </PosterFlow>
      ) : (
        <Shelf>
          {entry.items.map((c, i) => (
            <div key={c.key} className={`${wide ? 'w-[260px]' : 'w-[150px]'} shrink-0`}>
              {renderCard(c, i)}
            </div>
          ))}
        </Shelf>
      )}
    </section>
  );
};

/** 16:9 "My Media" card for an independent local media library. */
const LocalHomeLibraryCard: React.FC<{ entry: LocalLibraryHomeEntry; index: number; onOpen: () => void }> = ({ entry, index, onOpen }) => {
  const tr = useT();
  const sampleItem = entry.items[0]?.item ?? entry.items[0]?.sample;
  return (
    <div className="media-card anim-item group" style={{ '--i': index } as React.CSSProperties}>
      <div role="button" tabIndex={0} onClick={onOpen} onKeyDown={(e) => e.key === 'Enter' && onOpen()} className="media-frame relative aspect-video w-full overflow-hidden">
        {entry.coverUrl ? (
          <img src={entry.coverUrl} alt="" draggable={false} loading="lazy" className="media-art h-full w-full object-cover" />
        ) : entry.coverPosterUrl ? (
          <BackdropPosterFallback src={entry.coverPosterUrl} />
        ) : (
          <PosterArt media={{ ...(sampleItem ?? ({} as MediaItem)), id: entry.library.id, title: entry.library.name, kind: 'movie' } as MediaItem} aspect="wide" className="media-art" />
        )}
        <span className="pointer-events-none absolute top-2.5 left-2.5 flex items-center gap-1 rounded-full px-2 py-0.5 text-[11px] font-medium text-white/95" style={{ background: 'rgba(12,13,16,0.58)', backdropFilter: 'blur(6px)' }}>
          <Icon name={libraryTypeIcon(entry.library.type)} size={12} still />
          {tr(`localLib.types.${entry.library.type}` as MessageKey)}
        </span>
      </div>
      <div className="mt-2.5 flex items-baseline gap-2 px-0.5">
        <span className="t-base truncate font-medium">{entry.library.name}</span>
        <span className="t-xs shrink-0" style={{ color: 'var(--ink-3)' }}>
          {tr('home.itemCount', { count: entry.total })}
        </span>
      </div>
    </div>
  );
};

/** The page open over the home, if any. */
function useHomePage() {
  const [detail, setDetail] = useState<MediaItem | null>(null);
  const [show, setShow] = useState<OpenShow | null>(null);
  const [localShow, setLocalShow] = useState<OpenLocalShow | null>(null);
  const page = detail ? (
    <MediaDetail item={detail} onBack={() => setDetail(null)} />
  ) : localShow ? (
    <Suspense
      fallback={
        <div className="flex min-h-[320px] items-center justify-center" style={{ color: 'var(--ink-3)' }}>
          <span className="spinner anim-fade" style={{ width: 22, height: 22 }} />
        </div>
      }
    >
      <LocalLibraryShowPage key={`${localShow.libraryId}:${localShow.card.key}`} libraryId={localShow.libraryId} card={localShow.card} onBack={() => setLocalShow(null)} />
    </Suspense>
  ) : show ? (
    <FolderShowPage key={show.show.key} src={show.show.src} path={show.show.path} name={show.show.name} posterUrl={show.posterUrl} onBack={() => setShow(null)} />
  ) : null;
  return { page, setDetail, setShow, setLocalShow };
}

/** Poster rows of the user's own folders: 最近添加, 收藏, each library, 随便看看. A show is one poster. */
const LibraryRows: React.FC<{ libraries: Library[]; library?: string; onOpen: (m: MediaItem) => void; onOpenShow: (s: OpenShow) => void; showRecent?: boolean }> = ({ libraries, library = '', onOpen, onOpenShow, showRecent = true }) => {
  const tr = useT();
  const { setNav, favoriteIds, media, settings } = useApp();
  const wrap = Boolean(settings.homeWrap);
  const shown = library ? libraries.filter((l) => l.key === library) : libraries;
  const all = useMemo(() => shown.flatMap((l) => l.items), [shown]);
  const recent = useMemo(() => shelfUnits([...all].sort((a, b) => (b.modTime ?? 0) - (a.modTime ?? 0))).slice(0, 30), [all]);
  const favs = useMemo<ShelfUnit[]>(() => media.filter((m) => favoriteIds.has(m.id)).slice(0, 30).map((item) => ({ item })), [media, favoriteIds]);
  const units = useMemo(() => shown.flatMap((l) => l.units), [shown]);
  const picks = useMemo(() => dailyPicks(units, 18), [units]);
  // key: a library's own key, not its name (two libraries may share one).
  const card = ({ item, show }: ShelfUnit, i: number) => (show ? <ShelfShowCard show={show} index={Math.min(i, 10)} onOpenShow={onOpenShow} /> : <PosterCard item={item} index={Math.min(i, 10)} onOpen={item.remoteId ? () => onOpen(item) : undefined} />);
  const row = (key: string, title: string, items: ShelfUnit[], meta?: React.ReactNode, onMore?: () => void, lines = 2) =>
    items.length ? (
      <section key={key}>
        <SectionHead title={title} meta={meta} onMore={onMore} />
        {wrap ? (
          <PosterFlow count={items.length} rows={lines}>
            {(i) => <React.Fragment key={items[i].show ? items[i].show!.key : items[i].item.id}>{card(items[i], i)}</React.Fragment>}
          </PosterFlow>
        ) : (
          <Shelf>
            {items.map((u, i) => (
              <div key={u.show ? u.show.key : u.item.id} className="w-[150px] shrink-0">
                {card(u, i)}
              </div>
            ))}
          </Shelf>
        )}
      </section>
    ) : null;
  return (
    <>
      {showRecent && !library && libraries.length > 1 && row('recent', tr('home.recentlyAdded'), recent)}
      {!library && row('favorites', tr('nav.favorites'), favs, favs.length, () => setNav('favorites'))}
      {shown.map((l) => row(`lib:${l.key}`, l.name, wrap ? l.units : l.units.slice(0, 30), tr('home.itemCount', { count: l.units.length }), () => setNav(browseTarget(l)), library ? 8 : 4))}
      {!library && units.length > 12 && row('discover', tr('home.discover'), picks)}
    </>
  );
};

const LibraryHome: React.FC<{ onOpenAddServer: () => void; onAddLibrary?: () => void }> = ({ onOpenAddServer, onAddLibrary }) => {
  const tr = useT();
  const { media, history, scanning, settings, updateSettings, setNav } = useApp();
  const libraries = useLibraries();
  const localHome = useLocalHome(24);
  const cont = useContinue(false);
  const [library, setLibrary] = useState('');
  const { page, setDetail, setShow, setLocalShow } = useHomePage();
  const isLocalTab = library.startsWith('locallib:');
  const shownLocal = useMemo(
    () => (isLocalTab ? localHome.libraries.filter((l) => `locallib:${l.library.id}` === library) : library ? [] : localHome.libraries),
    [library, isLocalTab, localHome.libraries],
  );
  const shown = useMemo(() => (isLocalTab ? [] : library ? libraries.filter((l) => l.key === library) : libraries), [library, isLocalTab, libraries]);
  const { items: shareHeroItems, metas: shareHeroMetas } = useHero(isLocalTab ? '' : library, shown);
  const localHeroRaw = useMemo(() => {
    if (isLocalTab) {
      const target = shownLocal[0];
      if (!target) return [];
      return target.items
        .filter((c) => c.backdropUrl && (c.item || c.sample))
        .slice(0, HERO_MAX)
        .map((c) => ({ ...(c.item ?? c.sample)!, title: c.title, originalTitle: c.originalTitle || (c.item ?? c.sample)!.originalTitle, year: c.year || (c.item ?? c.sample)!.year, library: target.library.name, backdropUrl: c.backdropUrl }));
    }
    return library ? [] : localHome.hero;
  }, [isLocalTab, shownLocal, library, localHome.hero]);
  const localHeroMetasArr = useMetaList(localHeroRaw);
  const { heroItems, heroMetas } = useMemo(() => {
    const items: MediaItem[] = [];
    const metas: Record<string, MetaView> = { ...shareHeroMetas };
    const seen = new Set<string>();
    localHeroRaw.forEach((raw, i) => {
      if (items.length >= HERO_MAX || seen.has(raw.id)) return;
      seen.add(raw.id);
      const m = localHeroMetasArr[i];
      items.push(raw);
      if (m) metas[raw.id] = m;
    });
    for (const it of shareHeroItems) {
      if (items.length >= HERO_MAX || seen.has(it.id)) continue;
      seen.add(it.id);
      items.push(it);
    }
    return { heroItems: items, heroMetas: metas };
  }, [localHeroRaw, localHeroMetasArr, shareHeroItems, shareHeroMetas]);

  const allTabs = useMemo(
    () => [
      ...localHome.libraries.map((l) => ({ key: `locallib:${l.library.id}`, name: l.library.name })),
      ...libraries.map((l) => ({ key: l.key, name: l.name })),
    ],
    [localHome.libraries, libraries],
  );

  if (libraries.length === 0 && localHome.libraries.length === 0 && cont.length === 0 && !scanning) {
    return <WelcomeHome onOpenAddServer={onOpenAddServer} onAddLibrary={onAddLibrary} empty={media.length === 0 && history.length === 0} />;
  }
  return (
    <HomeStage page={page}>
    <div className="space-y-9 pt-1 pb-20">
      {heroItems.length > 0 && <LibraryHero items={heroItems} metas={heroMetas} libraries={allTabs} library={library} onLibrary={setLibrary} onOpen={setDetail} />}
      <div className="space-y-9 px-6">
        {heroItems.length === 0 && allTabs.length > 1 && (
          <div className="flex flex-wrap gap-1.5">
            {[{ key: '', name: tr('common.all') }, ...allTabs].map((l) => (
              <button key={l.key} type="button" onClick={() => setLibrary(l.key)} className="btn" data-size="sm" style={library === l.key ? { background: 'var(--accent)', color: 'var(--accent-fg)' } : undefined}>
                {l.name}
              </button>
            ))}
          </div>
        )}
        {!library && <ContinueRow rows={cont} />}
        {libraries.length === 0 && localHome.libraries.length === 0 && !settings.hiddenTips?.includes('library-empty') && (
          <div className="anim-fade flex items-center gap-3 rounded-[14px] px-4 py-3" style={{ background: 'var(--accent-soft)', color: 'var(--accent-ink)' }}>
            <Icon name="library-plus" size={18} still />
            <span className="t-base flex-1">{tr('home.emptyLibraryTip')}</span>
            {onAddLibrary && (
              <Button size="sm" variant="primary" onClick={onAddLibrary}>
                {tr('nav.newLibrary')}
              </Button>
            )}
            <Button size="sm" variant={onAddLibrary ? 'ghost' : 'primary'} onClick={() => setNav('servers')}>
              {tr('home.pickFolders')}
            </Button>
            <IconButton glyph="x" label={tr('common.dontShowAgain')} size="xs" onClick={() => updateSettings({ hiddenTips: [...(settings.hiddenTips ?? []), 'library-empty'] })} />
          </div>
        )}
        {shownLocal.map((hl) => (
          <LocalLibRow key={hl.library.id} entry={hl} onOpenShow={setLocalShow} lines={isLocalTab ? 8 : 4} />
        ))}
        {!isLocalTab && <LibraryRows libraries={libraries} library={library} onOpen={setDetail} onOpenShow={setShow} />}
        {scanning && media.length === 0 && localHome.libraries.length === 0 && (
          <div className="flex gap-4">
            {Array.from({ length: 6 }).map((_, i) => (
              <div key={i} className="skeleton aspect-[2/3] w-[150px] rounded-[var(--radius-card)]" />
            ))}
          </div>
        )}
      </div>
    </div>
    </HomeStage>
  );
};

/* ---------- 媒体中心: Jellyfin / Emby first, with the user's folders ---------- */

function useAllHomes(): { homes: MSHome[]; loading: boolean; servers: number } {
  const { servers, history, isDesktop } = useApp();
  const ids = servers.filter((s) => isMediaServerProtocol(s.protocol)).map((s) => s.id);
  const { homes, loading } = useMSHomes(ids, history[0]?.playedAt ?? 0, isDesktop);
  return { homes, loading, servers: ids.length };
}

/** Takes turns from each list (featured from several servers). */
function interleave<T>(lists: T[][], max: number): T[] {
  const out: T[] = [];
  for (let i = 0; out.length < max && lists.some((l) => i < l.length); i++) for (const l of lists) if (i < l.length && out.length < max) out.push(l[i]);
  return out;
}

const MediaHome: React.FC<{ onOpenAddServer: () => void; onAddLibrary?: () => void }> = ({ onOpenAddServer, onAddLibrary }) => {
  const tr = useT();
  const { setNav, settings } = useApp();
  const { homes, loading, servers } = useAllHomes();
  const libraries = useLibraries();
  const localHome = useLocalHome(24);
  const cont = useContinue(true);
  const { page, setDetail, setShow, setLocalShow } = useHomePage();
  const featured = useMemo(() => interleave(homes.map((h) => h.featured), 10), [homes]);
  const resume = useMemo(() => interleave(homes.map((h) => h.resume), 24), [homes]);
  const nextUp = useMemo(() => interleave(homes.map((h) => h.nextUp), 24), [homes]);
  const favs = useMemo(() => homes.flatMap((h) => h.favorites).slice(0, 30), [homes]);
  const localHeroMetasArr = useMetaList(servers === 0 ? localHome.hero : []);
  const localHeroMetas = useMemo(() => {
    const out: Record<string, MetaView> = {};
    localHome.hero.forEach((it, i) => {
      const m = localHeroMetasArr[i];
      if (m) out[it.id] = m;
    });
    return out;
  }, [localHome.hero, localHeroMetasArr]);
  const multi = homes.length > 1;
  const myMediaCount = homes.reduce((n, h) => n + h.views.length, 0) + localHome.libraries.length + libraries.length;

  if (servers === 0) {
    return (
      <HomeStage page={page}>
      <div className="space-y-9 pt-1 pb-16">
        {localHome.hero.length > 0 && (
          <LibraryHero items={localHome.hero} metas={localHeroMetas} libraries={[]} library="" onLibrary={() => {}} onOpen={setDetail} />
        )}
        <div className="space-y-9 px-6">
          {(localHome.libraries.length > 0 || libraries.length > 0) && (
            <section>
              <SectionHead
                title={tr('home.mediaCenter.myMedia')}
                meta={localHome.libraries.length + libraries.length}
                action={
                  onAddLibrary ? (
                    <Button size="sm" variant="ghost" glyph="plus" onClick={onAddLibrary}>
                      {tr('nav.newLibrary')}
                    </Button>
                  ) : undefined
                }
              />
              <Shelf>
                {localHome.libraries.map((hl, i) => (
                  <div key={hl.library.id} className="w-[290px] shrink-0">
                    <LocalHomeLibraryCard entry={hl} index={i} onOpen={() => setNav(`library:${hl.library.id}`)} />
                  </div>
                ))}
                {libraries.map((l, i) => (
                  <div key={l.key} className="w-[290px] shrink-0">
                    <LocalLibraryCard library={l} index={i + localHome.libraries.length} onOpen={() => setNav(browseTarget(l))} />
                  </div>
                ))}
              </Shelf>
            </section>
          )}
          <ContinueRow rows={cont} />
          {localHome.libraries.map((hl) => (
            <LocalLibRow key={hl.library.id} entry={hl} onOpenShow={setLocalShow} />
          ))}
          <LibraryRows libraries={libraries} onOpen={setDetail} onOpenShow={setShow} />
          <div className="anim-fade flex items-center gap-4 rounded-[18px] px-5 py-4" style={{ background: 'var(--bg-raised)', boxShadow: 'var(--shadow-raised)' }}>
            <span className="flex gap-1.5">
              <ServerLogo protocol="Jellyfin" size={30} />
              <ServerLogo protocol="Emby" size={30} />
              <ServerLogo protocol="Plex" size={30} />
              <ServerLogo protocol="飞牛影视" size={30} />
            </span>
            <div className="min-w-0 flex-1">
              <div className="t-base font-semibold">{tr('home.mediaCenter.emptyTitle')}</div>
              <div className="t-xs mt-0.5" style={{ color: 'var(--ink-3)' }}>
                {tr('home.mediaCenter.emptyDesc')}
              </div>
            </div>
            {onAddLibrary && localHome.libraries.length === 0 && (
              <Button glyph="plus" onClick={onAddLibrary}>
                {tr('nav.newLibrary')}
              </Button>
            )}
            <Button variant="primary" glyph="plus" onClick={onOpenAddServer}>
              {tr('home.mediaCenter.connectBtn')}
            </Button>
          </div>
        </div>
      </div>
      </HomeStage>
    );
  }

  return (
    <HomeStage page={page}>
    <div className="space-y-9 pt-1 pb-20">
      {featured.length > 0 ? <MSHero items={featured} /> : loading ? <div className="skeleton mx-5 h-[420px] rounded-[22px]" /> : null}
      <div className="space-y-9 px-6">
        {myMediaCount > 0 && (
          <section>
            <SectionHead title={tr('home.mediaCenter.myMedia')} meta={myMediaCount} />
            <Shelf>
              {homes.flatMap((h) =>
                h.views.map((v, i) => (
                  <div key={`${h.serverId}-${v.id}`} className="w-[290px] shrink-0">
                    <MSLibraryCard item={v} index={i} caption={multi ? h.serverName : undefined} />
                  </div>
                )),
              )}
              {localHome.libraries.map((hl, i) => (
                <div key={hl.library.id} className="w-[290px] shrink-0">
                  <LocalHomeLibraryCard entry={hl} index={i} onOpen={() => setNav(`library:${hl.library.id}`)} />
                </div>
              ))}
              {libraries.map((l, i) => (
                <div key={l.key} className="w-[290px] shrink-0">
                  <LocalLibraryCard library={l} index={i + localHome.libraries.length} onOpen={() => setNav(browseTarget(l))} />
                </div>
              ))}
            </Shelf>
          </section>
        )}
        <ContinueRow rows={cont} extra={resume} />
        <MSRow title={tr('home.mediaCenter.nextUp')} kind="thumb" items={nextUp} showTime={false} />
        {homes.flatMap((h) =>
          h.latest.map((sh) => <MSRow key={`${h.serverId}-${sh.view.id}`} title={tr('home.mediaCenter.recentlyAddedIn', { name: sh.view.name })} meta={multi ? h.serverName : undefined} kind="poster" wrap={Boolean(settings.homeWrap)} items={sh.items} onMore={() => setNav(`browse:${h.serverId}:${encodeURIComponent('/' + sh.view.id)}` as MainNavId)} />),
        )}
        {localHome.libraries.map((hl) => (
          <LocalLibRow key={hl.library.id} entry={hl} onOpenShow={setLocalShow} />
        ))}
        {favs.length > 0 && (
          <section>
            <SectionHead title={tr('nav.favorites')} meta={favs.length} />
            {settings.homeWrap ? (
              <PosterFlow count={favs.length} rows={2}>
                {(i) => <MSPosterCard key={`${favs[i].serverId}-${favs[i].id}`} item={favs[i]} index={i} />}
              </PosterFlow>
            ) : (
              <Shelf>
                {favs.map((it, i) => (
                  <div key={`${it.serverId}-${it.id}`} className="w-[150px] shrink-0">
                    <MSPosterCard item={it} index={i} />
                  </div>
                ))}
              </Shelf>
            )}
          </section>
        )}
        <LibraryRows libraries={libraries} onOpen={setDetail} onOpenShow={setShow} showRecent={false} />
      </div>
    </div>
    </HomeStage>
  );
};

/** A folder added to the home, as a library card. */
const LocalLibraryCard: React.FC<{ library: Library; index: number; onOpen: () => void }> = ({ library, index, onOpen }) => {
  const tr = useT();
  const cover = library.items.find((m) => m.backdropUrl);
  return (
    <div className="media-card anim-item group" style={{ '--i': index } as React.CSSProperties}>
      <div role="button" tabIndex={0} onClick={onOpen} onKeyDown={(e) => e.key === 'Enter' && onOpen()} className="media-frame relative aspect-video w-full overflow-hidden">
        {cover ? <img src={cover.backdropUrl} alt="" draggable={false} loading="lazy" className="media-art h-full w-full object-cover" /> : <PosterArt media={{ ...(library.items[0] ?? ({} as MediaItem)), id: library.key, title: library.name, kind: 'movie' } as MediaItem} aspect="wide" className="media-art" />}
      </div>
      <div className="mt-2.5 flex items-baseline gap-2 px-0.5">
        <span className="t-base truncate font-medium">{library.name}</span>
        <span className="t-xs shrink-0" style={{ color: 'var(--ink-3)' }}>
          {tr('home.itemCount', { count: library.units.length })}
        </span>
      </div>
    </div>
  );
};

/* ---------- 欢迎页 ---------- */

function greetingKey(d = new Date()): MessageKey {
  const h = d.getHours();
  if (h < 5) return 'home.greetings.lateNight';
  if (h < 11) return 'home.greetings.morning';
  if (h < 13) return 'home.greetings.noon';
  if (h < 18) return 'home.greetings.afternoon';
  return 'home.greetings.evening';
}

const WEEK_KEYS: MessageKey[] = ['home.weekdays.sun', 'home.weekdays.mon', 'home.weekdays.tue', 'home.weekdays.wed', 'home.weekdays.thu', 'home.weekdays.fri', 'home.weekdays.sat'];

const WelcomeHome: React.FC<{ onOpenAddServer: () => void; onAddLibrary?: () => void; empty?: boolean }> = ({ onOpenAddServer, onAddLibrary, empty }) => {
  const tr = useT();
  const { openLocalFilePicker, pickAndAddShortcut, setNav, isDesktop, history, playRawPath, servers, libraries, settings, activeProfile } = useApp();
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const timer = window.setInterval(() => setNow(new Date()), 30_000);
    return () => window.clearInterval(timer);
  }, []);
  const name = settings.accountEnabled ? profileNameLabel(activeProfile.name) : '';
  return (
    <div className="mx-auto flex min-h-full max-w-[960px] flex-col justify-center px-8 py-10">
      <div className="anim-page mb-8 flex items-center gap-4">
        {settings.accountEnabled && <AccountAvatar profile={activeProfile} size={56} />}
        <div>
          <div className="text-[30px] leading-[1.2] font-semibold tracking-[-0.02em]">
            {tr(greetingKey(now))}
            {name ? `${tr('common.commaSep')}${name}` : ''}
          </div>
          <div className="t-base t-num mt-1" style={{ color: 'var(--ink-3)' }}>
            {tr('home.dateFmt', { month: now.getMonth() + 1, day: now.getDate(), weekday: tr(WEEK_KEYS[now.getDay()]) })}
          </div>
        </div>
      </div>

      <div className="grid grid-cols-1 gap-3.5 sm:grid-cols-3">
        <ActionCard index={1} icon="film" hue="#3b7bf6" title={tr('home.welcome.openLocalTitle')} text={tr('home.welcome.openLocalText')} kbd={modKbd('O')} onClick={() => void openLocalFilePicker()} />
        <ActionCard index={2} icon="folder-plus" hue="#f2711c" title={tr('home.welcome.addFolderTitle')} text={tr('home.welcome.addFolderText')} onClick={() => (isDesktop ? void pickAndAddShortcut() : setNav('servers'))} />
        <ActionCard index={3} icon="server-rack" hue="#8b5cf6" title={tr('home.welcome.connectServerTitle')} text={tr('home.welcome.connectServerText')} onClick={onOpenAddServer} />
      </div>

      {(libraries.length > 0 || servers.length > 0 || onAddLibrary) && (
        <div className="anim-item mt-6 flex flex-wrap gap-2" style={{ '--i': 4 } as React.CSSProperties}>
          {libraries.map((lib) => (
            <button key={lib.id} type="button" onClick={() => setNav(`library:${lib.id}`)} className="btn" data-kubai-trigger>
              <Icon name={libraryTypeIcon(lib.type)} size={15} still />
              {lib.name}
            </button>
          ))}
          {servers.map((s) => (
            <button key={s.id} type="button" onClick={() => setNav(`server:${s.id}`)} className="btn" data-kubai-trigger>
              <ServerLogo protocol={serverType(s)} size={15} still />
              {s.name}
              <span className="h-[7px] w-[7px] rounded-full" style={{ background: s.status === 'online' ? 'var(--ok)' : s.status === 'error' ? 'var(--err)' : 'var(--ink-4)' }} />
            </button>
          ))}
          {onAddLibrary && (
            <button type="button" onClick={onAddLibrary} className="btn" data-kubai-trigger>
              <Icon name="library-plus" size={15} still />
              {tr('nav.newLibrary')}
            </button>
          )}
        </div>
      )}

      {empty && servers.length === 0 && libraries.length === 0 && (
        <div className="t-base anim-item mt-8" style={{ '--i': 5, color: 'var(--ink-3)' } as React.CSSProperties}>
          {tr('home.welcome.tip')}
        </div>
      )}

      {history.length > 0 && !settings.welcomeRecentOff && (
        <div className="anim-item mt-10" style={{ '--i': 5 } as React.CSSProperties}>
          <SectionHead title={tr('home.welcome.recentlyPlayed')} />
          <div className="card p-1.5">
            {history.slice(0, 6).map((h) => (
              <button
                key={h.path}
                type="button"
                onClick={() => void playRawPath(h.path, h.title)}
                data-kubai-trigger
                className="ease-ui group flex h-14 w-full items-center gap-3 rounded-[12px] px-3 text-left hover:bg-[var(--row-hover)]"
              >
                <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full" style={{ background: 'var(--ctl-base)', color: 'var(--ink-2)' }}>
                  <Icon name="play" size={15} />
                </span>
                <span className="t-base min-w-0 flex-1 truncate font-medium">{(!isMediaServerProtocol(servers.find((s) => s.id === h.serverId)?.protocol) && playedFileName(h.path, h.serverId)) || prettyTitle(h.title)}</span>
                {h.durationSec > 0 && h.positionSec < h.durationSec - 20 && (
                  <span className="t-xs t-num shrink-0" style={{ color: 'var(--ink-3)' }}>
                    {Math.round((h.positionSec / h.durationSec) * 100)}%
                  </span>
                )}
              </button>
            ))}
          </div>
        </div>
      )}
    </div>
  );
};

/* ---------- Home ---------- */

/** The home page in the style the user picked (欢迎页, 片库, 媒体中心). */
export const HomeView: React.FC<{ onOpenAddServer: () => void; onAddLibrary?: () => void }> = ({ onOpenAddServer, onAddLibrary }) => {
  const tr = useT();
  const { settings, updateSettings } = useApp();
  const menu = useContextMenu();
  const style = settings.homeStyle || 'library';
  const onContextMenu = (e: React.MouseEvent) => {
    if ((e.target as HTMLElement).closest('.media-card, button, [role="button"], a, input')) return;
    menu.open(e, [{ type: 'label', label: tr('header.homeStyle') }, ...HOME_STYLES.map((s) => ({ label: s.label, icon: s.icon, checked: style === s.id, onSelect: () => updateSettings({ homeStyle: s.id }) }))]);
  };
  let body: React.ReactNode;
  if (style === 'welcome') body = <WelcomeHome onOpenAddServer={onOpenAddServer} onAddLibrary={onAddLibrary} />;
  else if (style === 'media') body = <MSStack root={<MediaHome onOpenAddServer={onOpenAddServer} onAddLibrary={onAddLibrary} />} render={renderMSRoute} />;
  else body = <LibraryHome onOpenAddServer={onOpenAddServer} onAddLibrary={onAddLibrary} />;
  return (
    <div key={style} data-once="" className="anim-fade min-h-full" onContextMenu={onContextMenu}>
      {body}
    </div>
  );
};
