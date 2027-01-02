import React, { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { useApp } from '../context/AppStore';
import { useT, type MessageKey } from '../i18n';
import { desktopBridge, errorMessage } from '../lib/bridge';
import { useBack } from '../lib/back';
import { consumePendingActorFilter, openLocalDetail, subscribeActorFilter, useLocalDetail } from '../lib/detail';
import { mainScroll, takePlace, toPlace, type Place } from '../lib/pages';
import { registerFolderItems } from '../lib/queue';
import { formatBytes } from '../lib/servers';
import { libraryTypeIcon } from '../lib/libraryIcons';
import { nextShowEpisode } from '../lib/localShowHelpers';
import { LibraryShowCard } from '../components/LocalLibraryShowCard';
import { LocalLibraryShowPage } from '../components/LocalLibraryShowPage';
import { PlayOrb, PosterCard, qualityChips } from '../components/MediaCard';
import { useItemMenus } from '../components/menus';
import { BackdropPosterFallback, PosterArt } from '../components/PosterArt';
import { useWatchedMarks } from '../components/watched';
import { Glyph, Icon } from '../components/icons/Icon';
import { useContextMenu, type MenuEntry } from '../components/ui/ContextMenu';
import { MenuItem, Popover } from '../components/ui/Overlay';
import { Button, EmptyState, IconButton, Segmented } from '../components/ui/Primitives';
import type {
  DirListing,
  HistoryEntry,
  LocalLibrary,
  LocalLibraryActorFacet,
  LocalLibraryCard,
  LocalLibraryFilter,
  LocalLibraryPage,
  LocalLibrarySortBy,
  MediaItem,
} from '../types/app';

type LibraryView = 'poster' | 'backdrop' | 'folder' | 'list';

const PAGE_SIZE = 240;
const GRID_GAP_X = 16;
const GRID_GAP_Y = 24;
const CARD_CAPTION_H = 52; // mt-2.5 (10px) + fixed 42px two-line caption
const GRID_OVERSCAN_ROWS = 5;
const LIST_ROW_H = 60;
const LIST_OVERSCAN_ROWS = 14;

const SORTS: { key: LocalLibrarySortBy; labelKey: MessageKey; dir: 'asc' | 'desc' }[] = [
  { key: 'added', labelKey: 'localLib.sorts.added', dir: 'desc' },
  { key: 'release', labelKey: 'localLib.sorts.release', dir: 'desc' },
  { key: 'name', labelKey: 'localLib.sorts.name', dir: 'asc' },
  { key: 'year', labelKey: 'localLib.sorts.year', dir: 'desc' },
  { key: 'rating', labelKey: 'localLib.sorts.rating', dir: 'desc' },
  { key: 'random', labelKey: 'localLib.sorts.random', dir: 'asc' },
];

function folderDisplayName(p: string): string {
  const clean = p.replace(/[/\\]+$/, '');
  const parts = clean.split(/[/\\]/).filter(Boolean);
  return parts[parts.length - 1] || p;
}

function defaultViewFor(lib: LocalLibrary): LibraryView {
  if (lib.viewMode === 'poster' || lib.viewMode === 'backdrop' || lib.viewMode === 'folder' || lib.viewMode === 'list') {
    return lib.viewMode;
  }
  return lib.type === 'vr' ? 'backdrop' : 'poster';
}

function resumeMoviePartIndex(
  parts: NonNullable<LocalLibraryCard['parts']>,
  isWatched: (m: MediaItem) => boolean,
  history: HistoryEntry[],
  fallbackIdx = 0,
): number {
  if (!parts.length) return 0;
  let bestInProg = -1;
  let bestPlayedAt = -1;
  let watchedCount = 0;
  let lastWatched = -1;
  parts.forEach((p, i) => {
    const done = isWatched(p.item);
    if (done) {
      watchedCount++;
      lastWatched = i;
      return;
    }
    const h = history.find((x) => x.path === p.item.path || x.mediaId === p.item.id);
    const prog = h && h.durationSec > 0 ? h.positionSec / h.durationSec : p.progress ?? 0;
    const playedAt = h?.playedAt ?? p.playedAt ?? 0;
    if (prog > 0.02 && prog < 0.95 && playedAt >= bestPlayedAt) {
      bestInProg = i;
      bestPlayedAt = playedAt;
    }
  });
  if (bestInProg >= 0) return bestInProg;
  if (watchedCount > 0 && watchedCount < parts.length) {
    for (let i = lastWatched + 1; i < parts.length; i++) if (!isWatched(parts[i].item)) return i;
    for (let i = 0; i < parts.length; i++) if (!isWatched(parts[i].item)) return i;
  }
  return Math.min(Math.max(0, fallbackIdx), parts.length - 1);
}

function mockQueryLibrary(
  lib: LocalLibrary,
  media: MediaItem[],
  watchedIds: Set<string>,
  favoriteIds: Set<string>,
  filter: LocalLibraryFilter,
  genre: string,
  year: number,
  search: string,
  sort: LocalLibrarySortBy,
  dir: 'asc' | 'desc',
): LocalLibraryPage {
  const filteredByType = media.filter((m) => {
    if (lib.type === 'movie') return m.kind === 'movie';
    if (lib.type === 'tv') return m.kind === 'series';
    if (lib.type === 'anime') return m.kind === 'anime';
    return true;
  });
  const cards: LocalLibraryCard[] = filteredByType.map((m, idx) => ({
    kind: m.kind === 'series' || m.kind === 'anime' ? 'show' : 'movie',
    key: m.id,
    title: m.title,
    originalTitle: m.originalTitle,
    year: m.year,
    rating: 8.2,
    posterUrl: m.posterUrl,
    backdropUrl: m.backdropUrl,
    genres: [],
    addedAt: m.modTime ?? Date.now() - idx * 3600_000,
    matched: true,
    watched: watchedIds.has(m.id),
    favorite: favoriteIds.has(m.id),
    progress: m.progress,
    item: m,
    sample: m,
    episodeCount: m.kind === 'series' || m.kind === 'anime' ? 12 : undefined,
    watchedCount: watchedIds.has(m.id) ? 12 : 0,
    seasonCount: m.kind === 'series' || m.kind === 'anime' ? 1 : undefined,
    episodeIds: [m.id],
    rootFolders: lib.folders.slice(0, 1),
  }));
  const years = [...new Set(cards.map((c) => c.year ?? 0).filter((y) => y > 0))].sort((a, b) => b - a);
  const q = search.trim().toLowerCase();
  const shown = cards.filter((c) => {
    if (filter === 'unplayed' && c.watched) return false;
    if (filter === 'played' && !c.watched) return false;
    if (filter === 'favorite' && !c.favorite) return false;
    if (filter === 'unmatched' && c.matched) return false;
    if (genre && !(c.genres ?? []).includes(genre)) return false;
    if (year > 0 && c.year !== year) return false;
    if (q && !c.title.toLowerCase().includes(q) && !(c.originalTitle ?? '').toLowerCase().includes(q)) return false;
    return true;
  });
  const sign = dir === 'asc' ? 1 : -1;
  shown.sort((a, b) => {
    let r = 0;
    if (sort === 'name') r = a.title.localeCompare(b.title, 'zh-CN', { numeric: true });
    else if (sort === 'release') {
      const ka = a.releaseDate || (a.year ? `${a.year}-00-00` : '');
      const kb = b.releaseDate || (b.year ? `${b.year}-00-00` : '');
      r = ka.localeCompare(kb);
    } else if (sort === 'year') r = (a.year ?? 0) - (b.year ?? 0);
    else if (sort === 'rating') r = (a.rating ?? 0) - (b.rating ?? 0);
    else r = (a.addedAt ?? 0) - (b.addedAt ?? 0);
    return r * sign;
  });
  return {
    items: shown,
    total: shown.length,
    totalFiles: filteredByType.length,
    facets: { genres: [], years, folders: lib.folders },
  };
}

/* ---------- Lightweight Memoized Movie Card & Row ---------- */

const SolidBadge: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <span
    className="inline-flex h-[18px] items-center rounded-[5px] px-1.5 text-[10px] font-bold tracking-[0.04em] text-white"
    style={{ background: 'rgba(12,13,16,0.74)', boxShadow: 'inset 0 0 0 0.5px rgba(255,255,255,0.2)' }}
  >
    {children}
  </span>
);

const LibraryMovieCard = React.memo<{
  card: LocalLibraryCard;
  index: number;
  wide: boolean;
  onOpen: (card: LocalLibraryCard) => void;
  onPlay: (card: LocalLibraryCard) => void;
  onToggleFav: (card: LocalLibraryCard) => void;
  onMenu: (e: React.MouseEvent, card: LocalLibraryCard) => void;
}>(({ card, index, wide, onOpen, onPlay, onToggleFav, onMenu }) => {
  const tr = useT();
  const item = card.item!;
  const poster = card.posterUrl || item.posterUrl;
  const backdrop = card.backdropUrl || item.backdropUrl;
  const chips = qualityChips(item);
  const progress = card.progress ?? 0;
  const multiPart = (card.parts?.length ?? 0) > 1;
  const canOpenDetail = card.matched || multiPart;
  const primary = canOpenDetail ? () => onOpen(card) : () => onPlay(card);
  const dateLabel = card.releaseDate || (card.year ? String(card.year) : '');
  const discBadge = multiPart ? tr('detail.discs.count', { count: card.parts!.length }) : card.partLabel;
  const sub = [dateLabel || null, card.rating ? `★ ${card.rating.toFixed(1)}` : null].filter(Boolean).join('\u2003');
  const animate = index < 18;

  return (
    <div
      className={`media-card ${animate ? 'anim-item ' : ''}group`}
      style={animate ? ({ '--i': Math.min(index, 12) } as React.CSSProperties) : undefined}
      onContextMenu={(e) => onMenu(e, card)}
    >
      <div
        role="button"
        tabIndex={0}
        aria-label={canOpenDetail ? tr('detail.viewDetailAria', { title: card.title }) : tr('detail.playAria', { title: card.title })}
        onClick={primary}
        onKeyDown={(e) => e.key === 'Enter' && primary()}
        className={`media-frame relative ${wide ? 'aspect-video' : 'aspect-[2/3]'} w-full overflow-hidden`}
      >
        {wide ? (
          backdrop ? (
            <img src={backdrop} alt="" draggable={false} loading="eager" decoding="async" className="media-art h-full w-full object-cover" />
          ) : poster ? (
            <BackdropPosterFallback src={poster} />
          ) : (
            <PosterArt media={item} aspect="wide" className="media-art" />
          )
        ) : poster || backdrop ? (
          <img src={poster || backdrop} alt="" draggable={false} loading="eager" decoding="async" className="media-art h-full w-full object-cover" />
        ) : (
          <PosterArt media={item} aspect="poster" className="media-art" />
        )}
        <div className="media-scrim pointer-events-none absolute inset-0" />
        {(discBadge || chips.length > 0) && (
          <div className="absolute top-2 left-2 flex gap-1">
            {discBadge && <SolidBadge>{discBadge}</SolidBadge>}
            {chips.map((c) => (
              <SolidBadge key={c}>{c}</SolidBadge>
            ))}
          </div>
        )}
        <button
          type="button"
          aria-label={card.favorite ? tr('detail.unfavorite') : tr('detail.favorite')}
          data-tip={card.favorite ? tr('detail.unfavorite') : tr('detail.favorite')}
          onClick={(e) => {
            e.stopPropagation();
            onToggleFav(card);
          }}
          style={{ backdropFilter: 'none', background: 'rgba(12,13,16,0.68)' }}
          className={`fav-btn absolute top-2 ${card.watched ? 'right-[38px]' : 'right-2'} flex h-8 w-8 items-center justify-center rounded-full ${card.favorite ? 'is-on' : ''}`}
        >
          <Icon name="heart" size={15} color={card.favorite ? '#ff4d6d' : '#fff'} />
        </button>
        {card.watched && (
          <span className="ms-corner ms-corner-done" aria-label={tr('detail.series.watched')}>
            <Glyph name="check" size={11} strokeWidth={3} />
          </span>
        )}
        <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
          <PlayOrb size={wide ? 48 : undefined} onPlay={canOpenDetail ? () => onPlay(card) : undefined} />
        </div>
        {!card.watched && progress > 0.02 && progress < 0.98 && (
          <div className="absolute inset-x-2.5 bottom-2.5 h-[3px] overflow-hidden rounded-full bg-white/25">
            <div className="h-full rounded-full" style={{ width: `${Math.round(progress * 100)}%`, background: 'var(--accent)' }} />
          </div>
        )}
      </div>
      <div className="mt-2.5 h-[42px] overflow-hidden px-0.5">
        <div className="t-base truncate font-medium" title={card.title}>
          {card.title}
        </div>
        <div className="t-xs t-num mt-0.5 truncate" style={{ color: 'var(--ink-3)' }}>
          {sub || '\u00a0'}
        </div>
      </div>
    </div>
  );
});

const LibraryMovieRow = React.memo<{
  card: LocalLibraryCard;
  onOpen: (card: LocalLibraryCard) => void;
  onPlay: (card: LocalLibraryCard) => void;
  onMenu: (e: React.MouseEvent, card: LocalLibraryCard) => void;
}>(({ card, onOpen, onPlay, onMenu }) => {
  const tr = useT();
  const item = card.item!;
  const art = card.backdropUrl || card.posterUrl || item.backdropUrl || item.posterUrl;
  const chips = qualityChips(item);
  const multiPart = (card.parts?.length ?? 0) > 1;
  const canOpenDetail = card.matched || multiPart;
  const primary = canOpenDetail ? () => onOpen(card) : () => onPlay(card);
  const discLabel = multiPart ? tr('detail.discs.count', { count: card.parts!.length }) : card.partLabel;
  const meta = [
    discLabel || null,
    card.releaseDate || (card.year ? String(card.year) : null),
    card.rating ? `★ ${card.rating.toFixed(1)}` : null,
    item.fileSize && item.fileSize !== '-' ? item.fileSize : null,
  ]
    .filter(Boolean)
    .join('\u3000');

  return (
    <div
      role="button"
      tabIndex={0}
      onClick={primary}
      onKeyDown={(e) => e.key === 'Enter' && primary()}
      onContextMenu={(e) => onMenu(e, card)}
      className="ease-ui group flex h-[60px] items-center gap-3.5 rounded-[12px] px-2.5 hover:bg-[var(--row-hover)]"
    >
      <div className="relative h-[44px] w-[78px] shrink-0 overflow-hidden rounded-[7px]" style={{ boxShadow: 'inset 0 0 0 0.5px var(--line)' }}>
        {art ? <img src={art} alt="" draggable={false} loading="lazy" decoding="async" className="h-full w-full object-cover" /> : <PosterArt media={item} aspect="wide" bare />}
      </div>
      <div className="min-w-0 flex-1">
        <div className="flex items-center gap-2">
          <span className="t-base min-w-0 truncate font-medium">{card.title}</span>
          {card.watched && (
            <span className="shrink-0" style={{ color: 'var(--ok)' }} data-tip={tr('detail.series.watched')}>
              <Glyph name="check" size={14} strokeWidth={2.6} />
            </span>
          )}
        </div>
        <div className="t-xs t-num truncate" style={{ color: 'var(--ink-3)' }}>
          {meta || item.path}
        </div>
      </div>
      {chips.length > 0 && (
        <div className="hidden shrink-0 gap-1 md:flex">
          {chips.map((c) => (
            <span key={c} className="inline-flex h-5 items-center rounded-[5px] px-1.5 text-[10px] font-bold" style={{ background: 'var(--ctl-base)', color: 'var(--ink-2)' }}>
              {c}
            </span>
          ))}
        </div>
      )}
      <span className="t-xs t-num w-[72px] shrink-0 text-right" style={{ color: 'var(--ink-3)' }}>
        {item.sizeBytes ? formatBytes(item.sizeBytes) : item.fileSize}
      </span>
      <button
        type="button"
        aria-label={tr('common.play')}
        onClick={(e) => {
          e.stopPropagation();
          onPlay(card);
        }}
        className="row-play flex h-8 w-8 shrink-0 items-center justify-center rounded-full"
        style={{ background: 'var(--accent)', color: 'var(--accent-fg)' }}
      >
        <Icon name="play" size={15} still />
      </button>
    </div>
  );
});

/* ---------- Show Row ---------- */

const LibraryShowRow = React.memo<{
  libraryId: string;
  card: LocalLibraryCard;
  onOpen: () => void;
}>(({ libraryId, card, onOpen }) => {
  const tr = useT();
  const { playItem, history, showToast, isDesktop } = useApp();
  const { isWatched } = useWatchedMarks();
  const total = card.episodeCount ?? 0;
  const done = card.watchedCount ?? 0;
  const all = total > 0 && done >= total;
  const art = card.backdropUrl || card.posterUrl;
  const playNext = (e: React.MouseEvent) => {
    e.stopPropagation();
    if (!isDesktop) {
      if (card.sample) playItem(card.sample);
      return;
    }
    void desktopBridge
      .localLibraryShow(libraryId, card.key)
      .then((d) => {
        if (!d.episodes.length) return;
        registerFolderItems(d.episodes.map((ep) => ep.item));
        playItem(nextShowEpisode(d.episodes, isWatched, history));
      })
      .catch((err) => showToast(errorMessage(err)));
  };
  return (
    <div
      role="button"
      tabIndex={0}
      onClick={onOpen}
      onKeyDown={(e) => e.key === 'Enter' && onOpen()}
      className="ease-ui group flex h-[60px] items-center gap-3.5 rounded-[12px] px-2.5 hover:bg-[var(--row-hover)]"
    >
      <div className="relative h-[44px] w-[78px] shrink-0 overflow-hidden rounded-[7px]" style={{ boxShadow: 'inset 0 0 0 0.5px var(--line)' }}>
        {art ? <img src={art} alt="" draggable={false} loading="lazy" decoding="async" className="h-full w-full object-cover" /> : <PosterArt media={{ ...(card.sample ?? ({} as MediaItem)), title: card.title }} aspect="wide" bare />}
        <span className="absolute right-1 bottom-1 inline-flex h-[16px] min-w-[16px] items-center justify-center rounded-full px-1 text-[10px] font-bold text-white" style={{ background: all ? 'var(--ok)' : 'rgba(12,13,16,0.65)' }}>
          {total}
        </span>
      </div>
      <div className="min-w-0 flex-1">
        <div className="t-base truncate font-medium">{card.title}</div>
        <div className="t-xs t-num truncate" style={{ color: 'var(--ink-3)' }}>
          {[card.releaseDate || card.year || null, tr('detail.series.episodesCount', { count: total }), all ? tr('detail.series.allWatched') : done > 0 ? tr('detail.series.watchedCount', { count: done }) : null].filter(Boolean).join('\u3000')}
        </div>
      </div>
      <button
        type="button"
        aria-label={tr('common.play')}
        onClick={playNext}
        className="row-play flex h-8 w-8 shrink-0 items-center justify-center rounded-full"
        style={{ background: 'var(--accent)', color: 'var(--accent-fg)' }}
      >
        <Icon name="play" size={15} still />
      </button>
    </div>
  );
});

/* ---------- Folder-tree view within a Local Library ---------- */

const LibraryFolderBrowser: React.FC<{ library: LocalLibrary; offlineRoots: string[] }> = ({ library, offlineRoots }) => {
  const tr = useT();
  const { isDesktop } = useApp();
  const [rootIdx, setRootIdx] = useState(0);
  const [relPath, setRelPath] = useState('/');
  const [listing, setListing] = useState<DirListing | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    setRootIdx(0);
    setRelPath('/');
  }, [library.id]);

  useEffect(() => {
    if (!isDesktop || !library.folders.length) {
      setListing(null);
      return;
    }
    let alive = true;
    setLoading(true);
    setError('');
    desktopBridge
      .localLibraryBrowseDir(library.id, rootIdx, relPath)
      .then((res) => alive && setListing(res))
      .catch((e) => alive && setError(errorMessage(e)))
      .finally(() => alive && setLoading(false));
    return () => {
      alive = false;
    };
  }, [isDesktop, library.id, library.folders.length, rootIdx, relPath]);

  const folders = useMemo(() => (listing?.entries ?? []).filter((e) => !e.media), [listing]);
  const files = useMemo(() => (listing?.entries ?? []).filter((e) => Boolean(e.media)), [listing]);

  useEffect(() => {
    if (files.length) registerFolderItems(files.map((f) => f.media!).filter(Boolean));
  }, [files]);

  if (!library.folders.length) {
    return <EmptyState icon="folder" title={tr('localLib.emptyTitle')} description={tr('localLib.emptyNoFolders')} />;
  }

  return (
    <div className="space-y-4">
      {library.folders.length > 1 && (
        <div className="flex flex-wrap items-center gap-1.5">
          {library.folders.map((root, i) => {
            const active = i === rootIdx;
            const offline = offlineRoots.includes(root);
            return (
              <button
                key={`${root}-${i}`}
                type="button"
                className="btn"
                data-size="sm"
                title={root}
                style={active ? { background: 'var(--accent)', color: 'var(--accent-fg)' } : undefined}
                onClick={() => {
                  setRootIdx(i);
                  setRelPath('/');
                }}
              >
                <Icon name="folder" size={14} still />
                <span>{folderDisplayName(root)}</span>
                {offline && <span className="opacity-70">({tr('localLib.rootOffline')})</span>}
              </button>
            );
          })}
        </div>
      )}

      {listing && (
        <div className="flex flex-wrap items-center gap-1">
          {relPath !== '/' && (
            <IconButton
              glyph="arrow-left"
              label={tr('browser.upLevel')}
              size="xs"
              onClick={() => setRelPath(relPath.replace(/\/[^/]+\/?$/, '') || '/')}
            />
          )}
          {listing.crumbs.map((c, idx) => (
            <React.Fragment key={c.path}>
              {idx > 0 && (
                <span style={{ color: 'var(--ink-4)' }}>
                  <Glyph name="chevron-right" size={12} />
                </span>
              )}
              <button
                type="button"
                disabled={idx === listing.crumbs.length - 1}
                onClick={() => setRelPath(c.path)}
                className="t-xs rounded-full px-2 py-1 hover:bg-[var(--row-hover)]"
                style={{ color: idx === listing.crumbs.length - 1 ? 'var(--ink-1)' : 'var(--ink-3)', fontWeight: idx === listing.crumbs.length - 1 ? 600 : 500 }}
              >
                {c.name}
              </button>
            </React.Fragment>
          ))}
        </div>
      )}

      {error ? (
        <EmptyState icon="circle-alert" title={tr('browser.openError')} description={error} />
      ) : loading && !listing ? (
        <div className="grid gap-2.5" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(220px, 1fr))' }}>
          {Array.from({ length: 6 }).map((_, i) => (
            <div key={i} className="skeleton h-[58px] rounded-[12px]" />
          ))}
        </div>
      ) : folders.length === 0 && files.length === 0 ? (
        <EmptyState icon="folder-open" title={tr('localLib.folderEmpty')} />
      ) : (
        <div className="space-y-5">
          {folders.length > 0 && (
            <div className="grid gap-2.5" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(220px, 1fr))' }}>
              {folders.map((f, i) => (
                <button
                  key={f.path}
                  type="button"
                  onClick={() => setRelPath(f.path)}
                  className="folder-tile anim-item group flex h-[58px] items-center gap-3 rounded-[14px] px-3 text-left"
                  style={{ '--i': Math.min(i, 12) } as React.CSSProperties}
                >
                  <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-[10px]" style={{ background: 'var(--accent-soft)', color: 'var(--accent-ink)' }}>
                    <Icon name="folder" level="nav" size={18} />
                  </span>
                  <span className="t-base min-w-0 flex-1 truncate font-medium">{f.name}</span>
                  <span className="opacity-0 transition-opacity group-hover:opacity-100" style={{ color: 'var(--ink-3)' }}>
                    <Glyph name="chevron-right" size={14} />
                  </span>
                </button>
              ))}
            </div>
          )}
          {files.length > 0 && (
            <div className="card-grid grid gap-x-4 gap-y-6" style={{ gridTemplateColumns: `repeat(auto-fill, minmax(${library.type === 'vr' ? 260 : 150}px, 1fr))` }}>
              {files.map((f, i) => (
                <PosterCard
                  key={f.path}
                  item={f.media!}
                  index={Math.min(i, 12)}
                  wide={library.type === 'vr'}
                  subtitle={[f.year || f.media?.year || null, f.size ? formatBytes(f.size) : null].filter(Boolean).join('\u2003')}
                />
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  );
};

/* ---------- Virtualized Windowed Grid & List ---------- */

/** Tracks [startRow, endRow) of a vertical container inside [data-main-scroll]
 * without forced getBoundingClientRect() reflows during scroll, re-rendering
 * ONLY when a row boundary is crossed. */
function useVirtualRows(
  containerRef: React.RefObject<HTMLDivElement | null>,
  rowCount: number,
  rowHeight: number,
  overscan: number,
  hasMore: boolean,
  onLoadMore: () => void,
  prefetchRows: number,
): [number, number] {
  const [range, setRange] = useState<[number, number]>(() => [0, Math.min(rowCount, 12)]);
  const onLoadMoreRef = useRef(onLoadMore);
  onLoadMoreRef.current = onLoadMore;

  useEffect(() => {
    const scroller = mainScroll();
    const el = containerRef.current;
    if (!scroller || !el || rowHeight <= 0) return undefined;

    let cachedGridTop = 0;
    let cachedViewH = scroller.clientHeight || 800;
    let visible = true;

    const recalcLayout = () => {
      const node = containerRef.current;
      if (!node) return;
      const rect = node.getBoundingClientRect();
      visible = rect.width > 0 || rect.height > 0;
      if (!visible) return;
      const sRect = scroller.getBoundingClientRect();
      cachedGridTop = rect.top - sRect.top + scroller.scrollTop;
      cachedViewH = scroller.clientHeight || 800;
    };

    const update = () => {
      if (rowCount === 0) {
        setRange((cur) => (cur[0] === 0 && cur[1] === 0 ? cur : [0, 0]));
        return;
      }
      if (!visible) {
        recalcLayout();
        if (!visible) return;
      }
      const st = scroller.scrollTop;
      const viewTop = Math.max(0, st - cachedGridTop);
      const viewBottom = Math.max(viewTop, st - cachedGridTop + cachedViewH);
      const start = Math.max(0, Math.floor(viewTop / rowHeight) - overscan);
      const end = Math.min(rowCount, Math.ceil(viewBottom / rowHeight) + overscan);
      setRange((cur) => (cur[0] === start && cur[1] === end ? cur : [start, end]));
      if (hasMore && end >= rowCount - prefetchRows) {
        onLoadMoreRef.current();
      }
    };

    const onResize = () => {
      recalcLayout();
      update();
    };

    recalcLayout();
    update();

    const ro = new ResizeObserver(onResize);
    ro.observe(scroller);
    if (el.parentElement) ro.observe(el.parentElement);
    scroller.addEventListener('scroll', update, { passive: true });
    window.addEventListener('resize', onResize, { passive: true });
    return () => {
      ro.disconnect();
      scroller.removeEventListener('scroll', update);
      window.removeEventListener('resize', onResize);
    };
  }, [containerRef, rowCount, rowHeight, overscan, hasMore, prefetchRows]);

  return [Math.min(range[0], rowCount), Math.min(range[1], rowCount)];
}

const VirtualLibraryGrid: React.FC<{
  items: LocalLibraryCard[];
  wide: boolean;
  hasMore: boolean;
  onLoadMore: () => void;
  renderCard: (card: LocalLibraryCard, index: number) => React.ReactNode;
}> = ({ items, wide, hasMore, onLoadMore, renderCard }) => {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const [width, setWidth] = useState(0);

  useLayoutEffect(() => {
    const el = containerRef.current;
    if (!el) return undefined;
    const sync = () => {
      const w = el.clientWidth;
      if (w > 0) setWidth((cur) => (Math.abs(cur - w) < 1 ? cur : w));
    };
    sync();
    const ro = new ResizeObserver(sync);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  const minCardW = wide ? 260 : 150;
  const effectiveW = width > 0 ? width : 1080;
  const cols = Math.max(1, Math.floor((effectiveW + GRID_GAP_X) / (minCardW + GRID_GAP_X)));
  const cardW = (effectiveW - GRID_GAP_X * (cols - 1)) / cols;
  const artH = wide ? (cardW * 9) / 16 : (cardW * 3) / 2;
  const cardH = Math.ceil(artH + CARD_CAPTION_H);
  const rowH = cardH + GRID_GAP_Y;
  const rowCount = Math.ceil(items.length / cols);
  const totalHeight = rowCount > 0 ? rowCount * rowH - GRID_GAP_Y : 0;

  const [startRow, endRow] = useVirtualRows(containerRef, rowCount, rowH, GRID_OVERSCAN_ROWS, hasMore, onLoadMore, 8);
  const startIdx = startRow * cols;
  const endIdx = Math.min(items.length, endRow * cols);
  const slice = items.slice(startIdx, endIdx);

  return (
    <div ref={containerRef} style={{ height: totalHeight, paddingTop: startRow * rowH, boxSizing: 'border-box', contain: 'layout style' }}>
      {slice.length > 0 && (
        <div
          className="lib-grid grid gap-x-4 gap-y-6"
          style={{
            gridTemplateColumns: `repeat(${cols}, minmax(0, 1fr))`,
            gridAutoRows: `${cardH}px`,
          }}
        >
          {slice.map((card, offset) => renderCard(card, startIdx + offset))}
        </div>
      )}
    </div>
  );
};

const VirtualLibraryList: React.FC<{
  items: LocalLibraryCard[];
  hasMore: boolean;
  onLoadMore: () => void;
  renderRow: (card: LocalLibraryCard, index: number) => React.ReactNode;
}> = ({ items, hasMore, onLoadMore, renderRow }) => {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const [startRow, endRow] = useVirtualRows(containerRef, items.length, LIST_ROW_H, LIST_OVERSCAN_ROWS, hasMore, onLoadMore, 24);
  const slice = items.slice(startRow, endRow);

  return (
    <div ref={containerRef} style={{ height: items.length * LIST_ROW_H, paddingTop: startRow * LIST_ROW_H, boxSizing: 'border-box', contain: 'layout style' }}>
      {slice.length > 0 && <div>{slice.map((card, offset) => renderRow(card, startRow + offset))}</div>}
    </div>
  );
};

/* ---------- Main View ---------- */

export const LocalLibraryView: React.FC<{ libraryId: string; onEditLibrary: (lib: LocalLibrary) => void }> = ({ libraryId, onEditLibrary }) => {
  const tr = useT();
  const menu = useContextMenu();
  const itemMenus = useItemMenus();
  const {
    libraries,
    libraryStatuses,
    libraryTick,
    scanLocalLibrary,
    cancelLibraryScan,
    scrapeLocalLibrary,
    playItem,
    toggleFavoriteOf,
    settings,
    isDesktop,
    media,
    watchedIds,
    favoriteIds,
    history,
    goBack,
  } = useApp();

  const library = libraries.find((l) => l.id === libraryId);
  const scanStatus = libraryStatuses[libraryId];
  const tick = libraryTick[libraryId] ?? 0;

  const storeKey = `mpg.locallib.${libraryId}`;
  const savedPrefs = useMemo(() => {
    try {
      return JSON.parse(localStorage.getItem(storeKey) || '{}') as {
        view?: LibraryView;
        sort?: LocalLibrarySortBy;
        dir?: 'asc' | 'desc';
        filter?: LocalLibraryFilter;
      };
    } catch {
      return {};
    }
  }, [storeKey]);

  const [view, setView] = useState<LibraryView>(() => savedPrefs.view ?? (library ? defaultViewFor(library) : 'poster'));
  const [sort, setSort] = useState<LocalLibrarySortBy>(() => savedPrefs.sort ?? (library?.sortBy || 'added'));
  const [dir, setDir] = useState<'asc' | 'desc'>(() => savedPrefs.dir ?? (library?.sortOrder || ((savedPrefs.sort ?? library?.sortBy ?? 'added') === 'name' ? 'asc' : 'desc')));
  const [filter, setFilter] = useState<LocalLibraryFilter>(() => savedPrefs.filter ?? 'all');
  const [genre, setGenre] = useState('');
  const [actor, setActor] = useState('');
  const [actorOpen, setActorOpen] = useState(false);
  const [actorQuery, setActorQuery] = useState('');
  const actorBtnRef = useRef<HTMLButtonElement | null>(null);
  const [year, setYear] = useState(0);
  const [folder, setFolder] = useState('');
  const [searchInput, setSearchInput] = useState('');
  const [search, setSearch] = useState('');
  const [seed, setSeed] = useState(() => Math.floor(Date.now() / 1000));

  useEffect(() => {
    if (!library) return;
    const pendingActor = consumePendingActorFilter(library.id);
    const nextView = savedPrefs.view ?? defaultViewFor(library);
    setView(pendingActor && nextView === 'folder' ? 'poster' : nextView);
    setSort(savedPrefs.sort ?? (library.sortBy || 'added'));
    setDir(savedPrefs.dir ?? (library.sortOrder || ((savedPrefs.sort ?? library.sortBy ?? 'added') === 'name' ? 'asc' : 'desc')));
    setFilter(pendingActor ? 'all' : savedPrefs.filter ?? 'all');
    setGenre('');
    setActor(pendingActor ?? '');
    setActorOpen(false);
    setActorQuery('');
    setYear(0);
    setFolder('');
    setSearchInput('');
    setSearch('');
  }, [libraryId, library?.id, savedPrefs]);

  useEffect(() => {
    return subscribeActorFilter((targetLibId, nextActor) => {
      if (targetLibId !== libraryId) return;
      consumePendingActorFilter(libraryId);
      setOpenShow(null);
      setView((cur) => (cur === 'folder' ? 'poster' : cur));
      setFilter('all');
      setGenre('');
      setYear(0);
      setFolder('');
      setSearchInput('');
      setSearch('');
      setActor(nextActor);
      setActorOpen(false);
      setActorQuery('');
      mainScroll()?.scrollTo({ top: 0 });
    });
  }, [libraryId]);

  useEffect(() => {
    try {
      localStorage.setItem(storeKey, JSON.stringify({ view, sort, dir, filter }));
    } catch {
      // ignore
    }
  }, [storeKey, view, sort, dir, filter]);

  useEffect(() => {
    const timer = window.setTimeout(() => setSearch(searchInput.trim()), 200);
    return () => window.clearTimeout(timer);
  }, [searchInput]);

  // Show overlay state (keeps scroll position underneath).
  const [openShow, setOpenShow] = useState<LocalLibraryCard | null>(null);
  const underPlace = useRef<Place | null>(null);
  const handleOpenShow = (card: LocalLibraryCard) => {
    underPlace.current = takePlace();
    setOpenShow(card);
    mainScroll()?.scrollTo({ top: 0 });
  };
  const closeShow = useCallback(() => setOpenShow(null), []);
  useLayoutEffect(() => {
    if (openShow !== null || !underPlace.current) return;
    toPlace(underPlace.current);
    underPlace.current = null;
  }, [openShow]);

  useBack(
    useCallback(() => {
      if (openShow) {
        setOpenShow(null);
        return;
      }
      goBack();
    }, [openShow, goBack]),
  );

  // Paginated query state.
  const [items, setItems] = useState<LocalLibraryCard[]>([]);
  const [total, setTotal] = useState(0);
  const [totalFiles, setTotalFiles] = useState(0);
  const [facets, setFacets] = useState<{ genres: string[]; actors?: LocalLibraryActorFacet[]; years: number[]; folders: string[] }>({ genres: [], actors: [], years: [], folders: [] });
  const [offlineRoots, setOfflineRoots] = useState<string[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const seqRef = useRef(0);
  const itemsLenRef = useRef(0);
  itemsLenRef.current = items.length;
  const loadingMoreRef = useRef(false);
  const hasLoadedRef = useRef(false);

  const { isWatched, setWatched } = useWatchedMarks();
  const isWatchedRef = useRef(isWatched);
  isWatchedRef.current = isWatched;
  const setWatchedRef = useRef(setWatched);
  setWatchedRef.current = setWatched;
  const historyRef = useRef(history);
  historyRef.current = history;
  const trRef = useRef(tr);
  trRef.current = tr;

  // Stable refs for memoized movie cards so pagination/filter re-renders never
  // force hundreds of already-mounted cards to re-render.
  const playItemRef = useRef(playItem);
  playItemRef.current = playItem;
  const toggleFavRef = useRef(toggleFavoriteOf);
  toggleFavRef.current = toggleFavoriteOf;
  const menuRef = useRef(menu);
  menuRef.current = menu;
  const itemMenusRef = useRef(itemMenus);
  itemMenusRef.current = itemMenus;

  const handleOpenMovie = useCallback((card: LocalLibraryCard) => {
    if (card.item) openLocalDetail(card.item, card.parts);
  }, []);

  const handlePlayMovie = useCallback((card: LocalLibraryCard) => {
    if (!card.item) return;
    if (card.parts && card.parts.length > 1) {
      const discItems = card.parts.map((p) => ({
        ...p.item,
        title: `${card.title || card.item!.title} ${p.label}`,
        posterUrl: card.posterUrl || p.item.posterUrl,
        backdropUrl: card.backdropUrl || p.item.backdropUrl,
        year: card.year || p.item.year,
      }));
      registerFolderItems(discItems);
      const idx = resumeMoviePartIndex(card.parts, isWatchedRef.current, historyRef.current, card.resumePart ?? 0);
      playItemRef.current(discItems[idx]);
      return;
    }
    playItemRef.current({
      ...card.item,
      title: card.title || card.item.title,
      posterUrl: card.posterUrl || card.item.posterUrl,
      backdropUrl: card.backdropUrl || card.item.backdropUrl,
      year: card.year || card.item.year,
    });
  }, []);

  const handleToggleFav = useCallback((card: LocalLibraryCard) => {
    if (!card.item) return;
    setItems((cur) => cur.map((c) => (c.key === card.key ? { ...c, favorite: !c.favorite } : c)));
    toggleFavRef.current(card.item);
  }, []);

  const handleMovieMenu = useCallback((e: React.MouseEvent, card: LocalLibraryCard) => {
    if (!card.item) return;
    const enriched: MediaItem = {
      ...card.item,
      title: card.title || card.item.title,
      posterUrl: card.posterUrl || card.item.posterUrl,
      backdropUrl: card.backdropUrl || card.item.backdropUrl,
      year: card.year || card.item.year,
    };
    if (card.parts && card.parts.length > 1) {
      const parts = card.parts;
      const allDone = parts.every((p) => isWatchedRef.current(p.item));
      const tFn = trRef.current;
      menuRef.current.open(e, () => [
        { label: tFn('detail.discs.heading') + ' / ' + tFn('home.detail'), icon: 'disc', onSelect: () => openLocalDetail(card.item!, parts) },
        {
          label: allDone ? tFn('detail.discs.markAllUnwatched') : tFn('detail.discs.markAllWatched'),
          icon: allDone ? 'eye-off' : 'circle-check',
          onSelect: () => setWatchedRef.current(parts.map((p) => p.item), !allDone),
        },
        { type: 'sep' },
        ...itemMenusRef.current.media(enriched),
      ]);
      return;
    }
    menuRef.current.open(e, () => itemMenusRef.current.media(enriched));
  }, []);

  const watchedSig = watchedIds.size;
  const favSig = favoriteIds.size;
  const playedAt = history[0]?.playedAt ?? 0;
  const showScrapedTitle = settings.showScrapedTitle;

  const fetchPage = useCallback(
    async (start: number, opts?: { silent?: boolean; limit?: number }) => {
      if (!library) return;
      const silent = Boolean(opts?.silent);
      const limit = opts?.limit ?? PAGE_SIZE;
      const my = ++seqRef.current;
      if (start === 0 && !silent) setLoading(true);
      if (start > 0) loadingMoreRef.current = true;
      if (!silent) setError('');
      try {
        let page: LocalLibraryPage;
        if (isDesktop) {
          page = await desktopBridge.localLibraryQuery(library.id, {
            filter,
            genre,
            actor,
            year,
            folder,
            search,
            sortBy: sort,
            sortOrder: dir,
            seed,
            start,
            limit,
          });
        } else {
          page = mockQueryLibrary(library, media, watchedIds, favoriteIds, filter, genre, year, search, sort, dir);
        }
        if (my !== seqRef.current) return;
        hasLoadedRef.current = true;
        setItems((cur) => (start === 0 ? page.items : [...cur, ...page.items]));
        setTotal(page.total);
        setTotalFiles(page.totalFiles);
        setFacets(page.facets ?? { genres: [], actors: [], years: [], folders: library.folders });
        setOfflineRoots(page.offlineRoots ?? []);
      } catch (e) {
        if (my === seqRef.current && !silent) setError(errorMessage(e));
      } finally {
        if (my === seqRef.current) {
          loadingMoreRef.current = false;
          if (!silent) setLoading(false);
        }
      }
    },
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [library?.id, isDesktop, filter, genre, actor, year, folder, search, sort, dir, seed],
  );

  // Query/filter/sort change: fetch fresh first page.
  useEffect(() => {
    if (view !== 'folder') void fetchPage(0, { silent: false, limit: PAGE_SIZE });
  }, [fetchPage, view]);

  // Background library updates or watched/favorite/history/title-mode changes:
  // silently refresh the currently loaded range without resetting scroll or flashing skeletons.
  useEffect(() => {
    if (view === 'folder' || !hasLoadedRef.current) return;
    void fetchPage(0, { silent: true, limit: Math.max(PAGE_SIZE, itemsLenRef.current) });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tick, watchedSig, favSig, playedAt, showScrapedTitle]);

  const loadMore = useCallback(() => {
    if (loading || loadingMoreRef.current) return;
    void fetchPage(itemsLenRef.current, { silent: false, limit: PAGE_SIZE });
  }, [loading, fetchPage]);

  // Register loaded movie items for prev/next playlist navigation.
  useEffect(() => {
    if (view === 'folder' || openShow) return;
    const movies = items.filter((c) => c.kind === 'movie' && c.item).map((c) => c.item!);
    if (movies.length) registerFolderItems(movies);
  }, [items, view, openShow]);

  // Floating sticky toolbar inside #chrome-sub (matching BrowserView & MediaServerView).
  const localDetail = useLocalDetail();
  const [barSlot, setBarSlot] = useState<HTMLElement | null>(null);
  useEffect(() => setBarSlot(document.getElementById('chrome-sub')), []);
  const barRef = useRef<HTMLDivElement | null>(null);
  const barUp = Boolean(barSlot) && !localDetail && !openShow && Boolean(library);

  useLayoutEffect(() => {
    const main = document.querySelector('main');
    const el = barRef.current;
    if (!barUp || !main || !el) return;
    const set = () => main.style.setProperty('--chrome-extra', `${Math.ceil(el.offsetHeight)}px`);
    set();
    const ro = new ResizeObserver(set);
    ro.observe(el);
    return () => {
      ro.disconnect();
      main.style.removeProperty('--chrome-extra');
    };
  }, [barUp]);

  if (!library) {
    return <EmptyState icon="library" title={tr('localLib.notFound')} description={tr('localLib.notFoundDesc')} />;
  }

  const scanning = Boolean(scanStatus?.running);
  const sortLabel = tr(SORTS.find((s) => s.key === sort)?.labelKey ?? 'localLib.sorts.added');
  const hasFilters = filter !== 'all' || Boolean(genre) || Boolean(actor) || year > 0 || Boolean(folder) || Boolean(search);

  const clearFilters = () => {
    setFilter('all');
    setGenre('');
    setActor('');
    setYear(0);
    setFolder('');
    setSearchInput('');
    setSearch('');
  };

  const actorFacets = facets.actors ?? [];
  const filteredActors = actorOpen
    ? actorQuery.trim()
      ? actorFacets.filter((a) => a.name.toLowerCase().includes(actorQuery.trim().toLowerCase()))
      : actorFacets.slice(0, 120)
    : [];

  const openMoreActions = (el: HTMLElement) => {
    const entries: MenuEntry[] = [
      { label: tr('localLib.scan'), icon: 'rotate-cw', disabled: scanning, onSelect: () => void scanLocalLibrary(library.id, false) },
      { label: tr('localLib.fullScan'), icon: 'sync', disabled: scanning, onSelect: () => void scanLocalLibrary(library.id, true) },
      ...(scanning ? [{ label: tr('localLib.cancelScan'), icon: 'x' as const, onSelect: () => cancelLibraryScan(library.id) }] : []),
      { type: 'sep' },
      { label: tr('localLib.scrapeUnmatched'), icon: 'wand', disabled: library.scrape?.mode === 'off', onSelect: () => void scrapeLocalLibrary(library.id, false) },
      { label: tr('localLib.rescrapeAll'), icon: 'sync', disabled: library.scrape?.mode === 'off', onSelect: () => void scrapeLocalLibrary(library.id, true) },
      { type: 'sep' },
      { label: tr('localLib.edit'), icon: 'pencil', onSelect: () => onEditLibrary(library) },
    ];
    menu.openAt(el, entries, 'end');
  };

  const toolbar = (
    <div className="flex flex-wrap items-center gap-2">
      <div className="flex min-w-0 items-center gap-2 pr-1">
        <span style={{ color: 'var(--accent-ink)' }}>
          <Icon name={libraryTypeIcon(library.type)} size={16} still />
        </span>
        <span className="t-xs t-num whitespace-nowrap" style={{ color: 'var(--ink-3)' }}>
          {tr('localLib.summaryFiles', { units: total || scanStatus?.unitCount || 0, files: totalFiles || scanStatus?.totalItems || 0 })}
        </span>
      </div>

      {view !== 'folder' && (
        <>
          <Segmented<LocalLibraryFilter>
            size="sm"
            value={filter}
            onChange={setFilter}
            options={[
              { value: 'all', label: tr('localLib.filters.all') },
              { value: 'unplayed', label: tr('localLib.filters.unplayed') },
              { value: 'played', label: tr('localLib.filters.played') },
              { value: 'favorite', label: tr('localLib.filters.favorite') },
              { value: 'unmatched', label: tr('localLib.filters.unmatched') },
            ]}
          />

          {facets.genres.length > 0 && (
            <button
              type="button"
              className="btn app-no-drag"
              data-size="sm"
              style={genre ? { background: 'var(--accent-soft-strong)', color: 'var(--accent-ink)' } : undefined}
              onClick={(e) =>
                menu.openAt(e.currentTarget, [
                  { label: tr('ms.allGenres'), checked: !genre, onSelect: () => setGenre('') },
                  { type: 'sep' },
                  ...facets.genres.map((g) => ({ label: g, checked: genre === g, onSelect: () => setGenre(g) })),
                ])
              }
            >
              <Icon name="tag" size={14} still />
              {genre || tr('ms.genre')}
              <Glyph name="chevron-down" size={11} />
            </button>
          )}

          {actorFacets.length > 0 && (
            <>
              <button
                ref={actorBtnRef}
                type="button"
                className="btn app-no-drag"
                data-size="sm"
                style={actor ? { background: 'var(--accent-soft-strong)', color: 'var(--accent-ink)' } : undefined}
                onClick={() => {
                  setActorQuery('');
                  setActorOpen((v) => !v);
                }}
              >
                <Icon name="user" size={14} still />
                <span className="max-w-[110px] truncate">{actor || tr('localLib.actorLabel')}</span>
                <Glyph name="chevron-down" size={11} />
              </button>
              <Popover open={actorOpen} onClose={() => setActorOpen(false)} anchor={actorBtnRef.current} align="start" width={248}>
                <div className="p-1 pb-1.5">
                  <div className="field" style={{ height: 30, borderRadius: 9, padding: '0 9px' }}>
                    <span className="flex shrink-0 items-center" style={{ color: 'var(--ink-3)' }}>
                      <Icon name="search" size={12} still />
                    </span>
                    <input
                      value={actorQuery}
                      onChange={(e) => setActorQuery(e.target.value)}
                      placeholder={tr('localLib.searchActors')}
                      autoFocus
                      className="t-xs"
                    />
                    {actorQuery && (
                      <button type="button" aria-label={tr('common.clear')} onClick={() => setActorQuery('')} style={{ color: 'var(--ink-3)' }}>
                        <Glyph name="x" size={11} />
                      </button>
                    )}
                  </div>
                </div>
                <div className="scroll-area max-h-[300px] overflow-y-auto" style={{ overscrollBehavior: 'contain' }}>
                  {!actorQuery.trim() && (
                    <>
                      <MenuItem
                        active={!actor}
                        onClick={() => {
                          setActor('');
                          setActorOpen(false);
                        }}
                        trailing={
                          !actor ? (
                            <span style={{ color: 'var(--accent-ink)' }}>
                              <Glyph name="check" size={14} strokeWidth={2} />
                            </span>
                          ) : undefined
                        }
                      >
                        {tr('localLib.allActors')}
                      </MenuItem>
                      <div className="my-1 h-px" style={{ background: 'var(--line)' }} />
                    </>
                  )}
                  {filteredActors.length === 0 ? (
                    <div className="t-xs px-3 py-4 text-center" style={{ color: 'var(--ink-3)' }}>
                      {tr('localLib.noActors')}
                    </div>
                  ) : (
                    filteredActors.map((a) => {
                      const active = actor.toLowerCase() === a.name.toLowerCase();
                      return (
                        <MenuItem
                          key={a.name}
                          active={active}
                          onClick={() => {
                            setActor(a.name);
                            setActorOpen(false);
                          }}
                          trailing={
                            <span className="t-xs t-num flex items-center gap-1.5" style={{ color: active ? 'var(--accent-ink)' : 'var(--ink-3)' }}>
                              {a.count}
                              {active && <Glyph name="check" size={13} strokeWidth={2} />}
                            </span>
                          }
                        >
                          <span className="truncate">{a.name}</span>
                        </MenuItem>
                      );
                    })
                  )}
                </div>
              </Popover>
            </>
          )}

          {facets.years.length > 0 && (
            <button
              type="button"
              className="btn app-no-drag"
              data-size="sm"
              style={year > 0 ? { background: 'var(--accent-soft-strong)', color: 'var(--accent-ink)' } : undefined}
              onClick={(e) =>
                menu.openAt(e.currentTarget, [
                  { label: tr('localLib.allYears'), checked: year === 0, onSelect: () => setYear(0) },
                  { type: 'sep' },
                  ...facets.years.map((y) => ({ label: String(y), checked: year === y, onSelect: () => setYear(y) })),
                ])
              }
            >
              <Icon name="calendar" size={14} still />
              {year > 0 ? year : tr('localLib.yearLabel')}
              <Glyph name="chevron-down" size={11} />
            </button>
          )}

          {facets.folders.length > 1 && (
            <button
              type="button"
              className="btn app-no-drag"
              data-size="sm"
              style={folder ? { background: 'var(--accent-soft-strong)', color: 'var(--accent-ink)' } : undefined}
              onClick={(e) =>
                menu.openAt(e.currentTarget, [
                  { label: tr('localLib.allFolders'), checked: !folder, onSelect: () => setFolder('') },
                  { type: 'sep' },
                  ...facets.folders.map((f) => ({ label: folderDisplayName(f), checked: folder === f, onSelect: () => setFolder(f) })),
                ])
              }
            >
              <Icon name="folder" size={14} still />
              <span className="max-w-[110px] truncate">{folder ? folderDisplayName(folder) : tr('localLib.folderLabel')}</span>
              <Glyph name="chevron-down" size={11} />
            </button>
          )}
        </>
      )}

      <span className="flex-1" />

      {view !== 'folder' && (
        <>
          <div className="field app-no-drag" style={{ height: 30, width: 175, borderRadius: 9999, padding: '0 10px' }}>
            <span className="flex shrink-0 items-center" style={{ color: 'var(--ink-3)' }}>
              <Icon name="search" size={13} still />
            </span>
            <input
              value={searchInput}
              onChange={(e) => setSearchInput(e.target.value)}
              placeholder={tr('localLib.searchPlaceholder', { name: library.name })}
              className="t-xs"
            />
            {searchInput && (
              <button type="button" aria-label={tr('common.clear')} onClick={() => setSearchInput('')} style={{ color: 'var(--ink-3)' }}>
                <Glyph name="x" size={11} />
              </button>
            )}
          </div>

          <div className="sort-pill app-no-drag flex h-[30px] items-center rounded-full" style={{ background: 'var(--ctl-base)' }}>
            <button
              type="button"
              data-tip={tr('browser.sortMode')}
              data-tip-side="bottom"
              className="sort-field ease-ui flex h-full items-center gap-1.5 rounded-l-full pr-1.5 pl-3 text-[12px] font-medium"
              onClick={(e) =>
                menu.openAt(
                  e.currentTarget,
                  SORTS.map((s) => ({
                    label: tr(s.labelKey),
                    checked: s.key === sort,
                    onSelect: () => {
                      setSort(s.key);
                      setDir(s.dir);
                      if (s.key === 'random') setSeed(Math.floor(Date.now() / 1000));
                    },
                  })),
                )
              }
            >
              <Icon name="sort" size={14} still />
              {sortLabel}
              <Glyph name="chevron-down" size={11} />
            </button>
            <span className="h-3.5 w-px" style={{ background: 'var(--line-strong)' }} />
            <button
              type="button"
              data-tip={dir === 'asc' ? tr('browser.sortAscTip') : tr('browser.sortDescTip')}
              data-tip-side="bottom"
              aria-label={dir === 'asc' ? tr('browser.sortAsc') : tr('browser.sortDesc')}
              className="sort-dir ease-ui flex h-full w-8 items-center justify-center rounded-r-full"
              onClick={() => {
                if (sort === 'random') setSeed((s) => s + 1);
                else setDir((d) => (d === 'asc' ? 'desc' : 'asc'));
              }}
            >
              <span className="flex transition-transform duration-300" style={{ transform: dir === 'asc' ? 'none' : 'rotate(180deg)', transitionTimingFunction: 'var(--ease-spring)' }}>
                <Glyph name="arrow-up" size={14} strokeWidth={1.9} />
              </span>
            </button>
          </div>
        </>
      )}

      <Segmented<LibraryView>
        size="sm"
        value={view}
        onChange={setView}
        options={[
          { value: 'poster', label: tr('localLib.views.poster'), icon: 'gallery-view' },
          { value: 'backdrop', label: tr('localLib.views.backdrop'), icon: 'image' },
          { value: 'folder', label: tr('localLib.views.folder'), icon: 'folder' },
          { value: 'list', label: tr('localLib.views.list'), icon: 'list' },
        ]}
      />

      <IconButton
        icon="rotate-cw"
        label={scanning ? tr('localLib.cancelScan') : tr('localLib.scan')}
        tipSide="bottom"
        size="sm"
        className={scanning ? '[&_svg]:animate-[spin_1s_linear_infinite]' : ''}
        onClick={() => (scanning ? cancelLibraryScan(library.id) : void scanLocalLibrary(library.id, false))}
      />
      <IconButton glyph="more" label={tr('common.more')} tipSide="bottom" size="sm" onClick={(e) => openMoreActions(e.currentTarget)} />
      <IconButton icon="pencil" label={tr('localLib.edit')} tipSide="bottom" size="sm" onClick={() => onEditLibrary(library)} />
    </div>
  );

  return (
    <>
      <div className={openShow ? 'hidden' : 'contents'}>
        <div
          className="min-h-full space-y-4 px-6 pt-1 pb-16"
          style={barUp ? { paddingTop: 'calc(var(--chrome-extra, 0px) + 4px)' } : undefined}
        >
          {barUp && barSlot ? (
            createPortal(
              <div ref={barRef} className="browse-bar mx-auto w-full max-w-[1680px] px-6 pt-1 pb-3">
                {toolbar}
              </div>,
              barSlot,
            )
          ) : (
            toolbar
          )}

          {/* Live Scan Banner */}
          {scanning && scanStatus && (
            <div className="anim-fade flex items-center gap-3 rounded-[14px] px-4 py-2.5" style={{ background: 'var(--accent-soft)', color: 'var(--accent-ink)' }}>
              <span className="spinner shrink-0" style={{ width: 14, height: 14 }} />
              <span className="t-xs min-w-0 flex-1 truncate font-medium">
                {scanStatus.phase === 'local-meta'
                  ? tr('localLib.scanningLocalMeta')
                  : tr('localLib.scanningWalking', { dirs: scanStatus.scannedDirs, files: scanStatus.scannedFiles })}
              </span>
              <Button size="sm" variant="ghost" onClick={() => cancelLibraryScan(library.id)}>
                {tr('localLib.cancelScan')}
              </Button>
            </div>
          )}

          {/* Offline Roots Banner */}
          {offlineRoots.length > 0 && (
            <div className="anim-fade flex items-center gap-2.5 rounded-[14px] px-4 py-2.5" style={{ background: 'var(--warn-soft)', color: 'var(--warn)' }}>
              <Icon name="circle-alert" size={16} still />
              <span className="t-xs min-w-0 flex-1 truncate font-medium">
                {tr('localLib.offlineBanner', { roots: offlineRoots.join(tr('common.commaSep')) })}
              </span>
            </div>
          )}

          {/* Body */}
          {view === 'folder' ? (
            <LibraryFolderBrowser library={library} offlineRoots={offlineRoots} />
          ) : error && items.length === 0 ? (
            <EmptyState icon="circle-alert" title={tr('browser.openError')} description={error}>
              <Button variant="primary" icon="rotate-cw" onClick={() => void fetchPage(0)}>
                {tr('common.retry')}
              </Button>
            </EmptyState>
          ) : !loading && items.length === 0 ? (
            hasFilters ? (
              <EmptyState icon="search" title={tr('localLib.noMatchTitle')} description={tr('localLib.noMatchDesc')}>
                <Button variant="primary" onClick={clearFilters}>
                  {tr('localLib.clearFilters')}
                </Button>
              </EmptyState>
            ) : library.folders.length === 0 ? (
              <EmptyState icon="folder-plus" title={tr('localLib.emptyTitle')} description={tr('localLib.emptyNoFolders')}>
                <Button variant="primary" icon="pencil" onClick={() => onEditLibrary(library)}>
                  {tr('localLib.edit')}
                </Button>
              </EmptyState>
            ) : (
              <EmptyState icon={libraryTypeIcon(library.type)} title={tr('localLib.emptyTitle')} description={tr('localLib.emptyDesc')}>
                <Button variant="primary" icon="rotate-cw" onClick={() => void scanLocalLibrary(library.id, false)}>
                  {tr('localLib.scan')}
                </Button>
                <Button icon="pencil" onClick={() => onEditLibrary(library)}>
                  {tr('localLib.edit')}
                </Button>
              </EmptyState>
            )
          ) : view === 'list' ? (
            <div className="card p-1.5">
              <VirtualLibraryList
                items={items}
                hasMore={items.length < total}
                onLoadMore={loadMore}
                renderRow={(card) =>
                  card.kind === 'show' ? (
                    <LibraryShowRow key={card.key} libraryId={library.id} card={card} onOpen={() => handleOpenShow(card)} />
                  ) : card.item ? (
                    <LibraryMovieRow key={card.key} card={card} onOpen={handleOpenMovie} onPlay={handlePlayMovie} onMenu={handleMovieMenu} />
                  ) : null
                }
              />
            </div>
          ) : loading && items.length === 0 ? (
            <div
              className="lib-grid grid gap-x-4 gap-y-6"
              style={{ gridTemplateColumns: `repeat(auto-fill, minmax(${view === 'backdrop' ? 260 : 150}px, 1fr))` }}
            >
              {Array.from({ length: 12 }).map((_, i) => (
                <div key={i} className={`skeleton ${view === 'backdrop' ? 'aspect-video' : 'aspect-[2/3]'} rounded-[var(--radius-card)]`} />
              ))}
            </div>
          ) : (
            <VirtualLibraryGrid
              items={items}
              wide={view === 'backdrop'}
              hasMore={items.length < total}
              onLoadMore={loadMore}
              renderCard={(card, i) =>
                card.kind === 'show' ? (
                  <LibraryShowCard key={card.key} libraryId={library.id} card={card} index={i} wide={view === 'backdrop'} onOpen={() => handleOpenShow(card)} />
                ) : card.item ? (
                  <LibraryMovieCard
                    key={card.key}
                    card={card}
                    index={i}
                    wide={view === 'backdrop'}
                    onOpen={handleOpenMovie}
                    onPlay={handlePlayMovie}
                    onToggleFav={handleToggleFav}
                    onMenu={handleMovieMenu}
                  />
                ) : null
              }
            />
          )}
        </div>
      </div>

      {openShow && <LocalLibraryShowPage key={openShow.key} libraryId={library.id} card={openShow} onBack={closeShow} />}
    </>
  );
};

export default LocalLibraryView;
