import { Stills } from './Stills';
import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { useApp } from '../context/AppStore';
import { useT } from '../i18n';
import { useBack } from '../lib/back';
import { formatDuration } from '../data/mockData';
import { Glyph, Icon } from './icons/Icon';
import { IconButton } from './ui/Primitives';
import { StickyBack } from './ui/StickyBack';
import { useContextMenu, type MenuEntry } from './ui/ContextMenu';
import { useItemMenus } from './menus';
import { PosterArt } from './PosterArt';
import { Art, PlayOrb } from './MediaCard';
import { CopyName, Overview } from './ms/MSPages';
import { useImmersive } from './ms/msCore';
import { useFullBackdrop } from '../lib/backdrop';
import { useLogo } from '../lib/logo';
import { metaKey, ownTitle, showsScrapedTitle, useMeta, withMeta } from '../lib/meta';
import { bySeason, WATCHED } from '../lib/nextUp';
import { resumeSec } from '../lib/resume';
import { openLocalDetail, useLocalDetail } from '../lib/detail';
import { registerFolderItems } from '../lib/queue';
import { workKey } from '../lib/workKey';
import { DownloadButton, SeasonDownloads } from './DownloadControls';
import { useWatchedMarks } from './watched';
import { canDownload, requestFromItem } from '../lib/downloads';
import { INITIAL_MEDIA } from '../data/mockData';
import type { HistoryEntry, MediaItem, MetaView } from '../types/app';

/*
 * Episodes of one series in one folder (files scraped as episodes of the
 * same show): one card on the folder's poster wall, and a page listing the
 * episodes by season, each playing or opening its own detail page.
 */

export interface LocalSeriesGroup {
  /** The show (lib/workKey). */
  key: string;
  /** The first episode's match: the show's title, artwork and story. */
  meta: MetaView;
  /** Main episodes and Season 0 specials in season and episode order. */
  episodes: { item: MediaItem; meta: MetaView }[];
  /** Bonus/extra videos (NCOP, NCED, BD Menu, PV, CM, Commentary) kept apart from episode counts & mark-all. */
  extras?: { item: MediaItem; meta: MetaView }[];
  /** Episode file paths colliding on the same (Season, Episode) number. */
  conflicts?: ReadonlySet<string>;
  /** Number of duplicate episode number slots detected. */
  conflictCount?: number;
}

/** The series a match is an episode of, or "" (a film, a show's page). */
export function seriesKey(m: MetaView | null | undefined): string {
  if (!m || m.kind !== 'tv' || !m.episode) return '';
  return workKey(m);
}

/**
 * Groups files by the series they were matched to; only series with two or
 * more episodes here make a group. Returns the groups by key and, for each
 * file path in a group, its group's key.
 */
export function groupEpisodes(files: MediaItem[], metas: (MetaView | null)[]): { groups: Map<string, LocalSeriesGroup>; of: Map<string, string> } {
  const all = new Map<string, LocalSeriesGroup>();
  files.forEach((item, i) => {
    const m = metas[i];
    const key = seriesKey(m);
    if (!key || !m) return;
    const g = all.get(key);
    if (g) g.episodes.push({ item, meta: m });
    else all.set(key, { key, meta: m, episodes: [{ item, meta: m }] });
  });
  const groups = new Map<string, LocalSeriesGroup>();
  const of = new Map<string, string>();
  for (const [key, g] of all) {
    if (g.episodes.length < 2) continue;
    g.episodes.sort((a, b) => bySeason(a.meta.season ?? 0, b.meta.season ?? 0) || (a.meta.episode ?? 0) - (b.meta.episode ?? 0) || a.item.path.localeCompare(b.item.path, 'zh-CN', { numeric: true }));
    // The show's details from an episode that has them (the first may be a
    // bare custom entry).
    g.meta = g.episodes.find((e) => e.meta.posterUrl)?.meta ?? g.episodes[0].meta;
    groups.set(key, g);
    for (const e of g.episodes) of.set(e.item.path, key);
  }
  return { groups, of };
}

/** "S01E03" or "S00E01" (empty when unnumbered). */
export function episodeCode(m: MetaView): string {
  if (!m.episode) return '';
  return `S${String(m.season ?? 0).padStart(2, '0')}E${String(m.episode).padStart(2, '0')}`;
}

/** Main numbered seasons drive counts, next-up, and mark-all; fall back to all
 * non-bonus episodes when a show has only specials/unnumbered entries. */
function primaryEpisodesOf(g: LocalSeriesGroup): { item: MediaItem; meta: MetaView }[] {
  const numbered = g.episodes.filter((e) => (e.meta.season ?? 0) > 0);
  return numbered.length > 0 ? numbered : g.episodes;
}

/** How far each file was watched (0..1): marked, else from the history. */
export function useWatched(): (item: MediaItem) => number {
  const { history } = useApp();
  const { isWatched } = useWatchedMarks();
  const byPath = useMemo(() => {
    const m = new Map<string, HistoryEntry>();
    for (const h of history) if (!m.has(h.path)) m.set(h.path, h);
    return m;
  }, [history]);
  return useCallback(
    (item: MediaItem) => {
      if (isWatched(item)) return 1;
      const h = byPath.get(item.path);
      if (h && h.durationSec > 0) return Math.min(1, h.positionSec / h.durationSec);
      if (h) return 0.01;
      return item.progress || 0;
    },
    [byPath, isWatched],
  );
}

const DONE = WATCHED;

/** The watched count, and the episode to go on with: the one left half way
 * (the latest played), else the one after the last finished, else the first.
 * Bonus extras are excluded; numbered seasons take precedence over specials. */
function useSeriesState(g: LocalSeriesGroup) {
  const { history } = useApp();
  const watched = useWatched();
  return useMemo(() => {
    const p = g.episodes.map((e) => watched(e.item));
    const primary = primaryEpisodesOf(g);
    const primaryIndices = primary.map((pe) => g.episodes.indexOf(pe)).filter((i) => i >= 0);
    const done = primaryIndices.filter((i) => p[i] >= DONE).length;
    const playedAt = (item: MediaItem) => history.find((h) => h.path === item.path)?.playedAt ?? 0;
    let next = -1;
    let latest = 0;
    for (const i of primaryIndices) {
      const x = p[i];
      if (x > 0.02 && x < DONE) {
        const t = playedAt(g.episodes[i].item);
        if (next < 0 || t > latest) {
          next = i;
          latest = t;
        }
      }
    }
    if (next < 0 && primaryIndices.length > 0) {
      let lastPos = -1;
      primaryIndices.forEach((idx, pos) => {
        if (p[idx] >= DONE) lastPos = pos;
      });
      next = lastPos >= 0 && lastPos + 1 < primaryIndices.length ? primaryIndices[lastPos + 1] : primaryIndices[0];
    }
    if (next < 0) next = 0;
    return { progress: p, done, primaryTotal: primaryIndices.length, next, resume: p[next] > 0.02 && p[next] < DONE ? p[next] : 0 };
  }, [g, history, watched]);
}

/** 全部标记为已看 / 未看: marks main episodes (never bonus extras). */
function useMarkAll(g: LocalSeriesGroup, done: number) {
  const t = useT();
  const { setWatched } = useWatchedMarks();
  const targets = primaryEpisodesOf(g);
  const all = targets.length > 0 && done >= targets.length;
  return { all, label: all ? t('detail.series.markAllUnwatched') : t('detail.series.markAllWatched'), run: () => setWatched(targets.map((e) => e.item), !all) };
}

/** A show's own title, or the folder's files' when 显示刮削后的片名 is off. */
function showTitle(g: LocalSeriesGroup): string {
  return (showsScrapedTitle() && g.meta.title) || g.episodes[0].item.title;
}

/** The show as a media item (for the placeholder artwork and the player). */
function showItem(g: LocalSeriesGroup): MediaItem {
  return { ...withMeta(g.episodes[0].item, g.meta), title: showTitle(g), episodeLabel: undefined };
}

/** Browser preview (?localseries=1): a scraped series of eight episodes, three watched. */
export function previewSeriesGroup(): LocalSeriesGroup {
  const base = INITIAL_MEDIA.find((m) => m.id === 'm-frieren')!;
  const names = ['魔法使的秘密', '真正的勇者', '南方勇者', '魂眠之地', '一级魔法使考试', '战斗的魔法使', '海市蜃楼', '迷宫的主人'];
  const episodes = names.map((episodeTitle, i) => {
    const n = 9 + i;
    const code = `S01E${String(n).padStart(2, '0')}`;
    const item: MediaItem = { ...base, id: `pv-frieren-${n}`, title: '葬送的芙莉莲', episodeLabel: code, serverId: 'srv-emby', path: `/Emby/Anime/Frieren/Season 1/Frieren.${code}.mkv`, progress: i < 3 ? 1 : i === 3 ? 0.4 : 0 };
    const meta: MetaView = { key: item.path, source: 'tmdb', id: 209867, kind: 'tv', title: '葬送的芙莉莲', originalTitle: '葬送のフリーレン', year: 2023, overview: '打倒魔王的勇者一行人踏上归途，精灵魔法使芙莉莲开始了一段了解人类的旅程。', tagline: '', genres: ['动画', '奇幻'], rating: 8.9, runtimeMin: 24, cast: [], locked: false, season: 1, episode: n, episodeTitle };
    return { item, meta };
  });
  return { key: 'tmdb|209867', meta: episodes[0].meta, episodes };
}

/* ---------- The card ---------- */

/** A series' card: a poster (the poster wall), or 16:9 (the icon view). */
export const SeriesCard: React.FC<{ group: LocalSeriesGroup; index?: number; wide?: boolean; onOpen: () => void }> = ({ group, index = 0, wide, onOpen }) => {
  const t = useT();
  const { playItem } = useApp();
  const menu = useContextMenu();
  const menus = useItemMenus();
  const st = useSeriesState(group);
  const mark = useMarkAll(group, st.done);
  const show = useMemo(() => showItem(group), [group]);
  const n = group.episodes.length;
  const nextEp = group.episodes[st.next];
  const playNext = () => playItem(withMeta(nextEp.item, nextEp.meta));
  const nextLabel = st.resume > 0 ? t('detail.series.continueEp', { code: episodeCode(nextEp.meta) }) : t('detail.series.playEp', { code: episodeCode(nextEp.meta) });
  const hint = st.resume > 0 ? t('detail.series.watchedTo', { code: episodeCode(nextEp.meta) }) : st.done >= n ? t('detail.series.allWatched') : st.done > 0 ? t('detail.series.watchedCount', { count: st.done }) : '';
  const watchedPct = st.done > 0 && st.done < n ? st.done / n : st.resume > 0 ? Math.max(st.done / n, 0.02) : 0;
  const onContextMenu = (e: React.MouseEvent) => {
    const items: MenuEntry[] = [
      { label: t('detail.series.viewAllEpisodes'), icon: 'tv', onSelect: onOpen },
      { label: nextLabel, icon: 'play', onSelect: playNext },
      { type: 'sep' },
      { label: mark.label, icon: mark.all ? 'eye-off' : 'circle-check', onSelect: mark.run },
      ...menus.rescrapeShow(group.episodes.map((e) => e.item)),
    ];
    menu.open(e, items);
  };
  const subtitle = [t('detail.series.episodesCount', { count: n }), hint].filter(Boolean).join('\u3000');
  if (wide) {
    const art = group.meta.backdropUrl;
    return (
      <div className="media-card anim-item group" style={{ '--i': index } as React.CSSProperties} onContextMenu={onContextMenu}>
        <div
          role="button"
          tabIndex={0}
          aria-label={t('detail.series.ariaLabel', { title: show.title, count: n })}
          onClick={onOpen}
          onKeyDown={(e) => e.key === 'Enter' && onOpen()}
          className="media-frame relative aspect-video w-full overflow-hidden"
        >
          {art ? <img src={art} alt="" draggable={false} loading="lazy" className="media-art h-full w-full object-cover" /> : <Art item={{ ...show, backdropUrl: undefined }} aspect="wide" bare />}
          <div className="media-scrim pointer-events-none absolute inset-0" />
          <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
            <PlayOrb size={48} onPlay={playNext} />
          </div>
          <div className="wide-caption absolute inset-x-3 bottom-3">
            <div className={`text-white ${watchedPct > 0 ? 'mb-2' : ''}`}>
              <span className="t-base block truncate font-semibold drop-shadow">{show.title}</span>
              <span className="t-xs t-num block truncate opacity-75">{subtitle}</span>
            </div>
            {watchedPct > 0 && (
              <div className="h-[3px] overflow-hidden rounded-full bg-white/25">
                <div className="h-full rounded-full" style={{ width: `${Math.round(watchedPct * 100)}%`, background: 'var(--accent)' }} />
              </div>
            )}
          </div>
        </div>
      </div>
    );
  }
  return (
    <div className="media-card anim-item group" style={{ '--i': index } as React.CSSProperties} onContextMenu={onContextMenu}>
      <div
        role="button"
        tabIndex={0}
        aria-label={t('detail.series.ariaLabel', { title: show.title, count: n })}
        onClick={onOpen}
        onKeyDown={(e) => e.key === 'Enter' && onOpen()}
        className="media-frame relative aspect-[2/3] w-full overflow-hidden"
      >
        {show.posterUrl ? (
          <img src={show.posterUrl} alt="" draggable={false} loading="lazy" className="media-art h-full w-full object-cover" />
        ) : (
          <PosterArt media={show} aspect="poster" className="media-art" />
        )}
        <div className="media-scrim pointer-events-none absolute inset-0" />
        <span
          className="absolute top-2 right-2 inline-flex h-[20px] min-w-[20px] items-center justify-center rounded-full px-1.5 text-[11px] font-bold text-white"
          style={{ background: 'rgba(12,13,16,0.6)' }}
        >
          {st.done >= n ? <Glyph name="check" size={12} strokeWidth={2.6} /> : n - st.done}
        </span>
        <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
          <PlayOrb onPlay={playNext} />
        </div>
        {watchedPct > 0 && (
          <div className="absolute inset-x-2.5 bottom-2.5 h-[3px] overflow-hidden rounded-full bg-white/25">
            <div className="h-full rounded-full" style={{ width: `${Math.round(watchedPct * 100)}%`, background: 'var(--accent)' }} />
          </div>
        )}
      </div>
      <div className="mt-2.5 px-0.5">
        <div className="t-base truncate font-medium" title={show.title}>
          {show.title}
        </div>
        <div className="t-xs t-num mt-0.5 truncate" style={{ color: 'var(--ink-3)' }}>
          {subtitle}
        </div>
      </div>
    </div>
  );
};

/** A series in the list view: one row in the place of its episodes. */
export const SeriesRow: React.FC<{ group: LocalSeriesGroup; index?: number; onOpen: () => void }> = ({ group, index = 0, onOpen }) => {
  const t = useT();
  const { playItem } = useApp();
  const menu = useContextMenu();
  const menus = useItemMenus();
  const st = useSeriesState(group);
  const mark = useMarkAll(group, st.done);
  const show = useMemo(() => showItem(group), [group]);
  const n = group.episodes.length;
  const nextEp = group.episodes[st.next];
  const playNext = () => playItem(withMeta(nextEp.item, nextEp.meta));
  const nextLabel = st.resume > 0 ? t('detail.series.continueEp', { code: episodeCode(nextEp.meta) }) : t('detail.series.playEp', { code: episodeCode(nextEp.meta) });
  const seasons = new Set(group.episodes.map((e) => e.meta.season ?? 0).filter((s) => s > 0)).size;
  const hint = st.resume > 0 ? t('detail.series.watchedTo', { code: episodeCode(nextEp.meta) }) : st.done >= n ? t('detail.series.allWatched') : st.done > 0 ? t('detail.series.watchedCount', { count: st.done }) : '';
  const sub = [seasons > 1 ? t('detail.series.seasonsAndEpisodes', { seasons, episodes: n }) : t('detail.series.episodesCount', { count: n }), hint].filter(Boolean).join('\u3000');
  const onContextMenu = (e: React.MouseEvent) =>
    menu.open(e, [
      { label: t('detail.series.viewAllEpisodes'), icon: 'tv', onSelect: onOpen },
      { label: nextLabel, icon: 'play', onSelect: playNext },
      { type: 'sep' },
      { label: mark.label, icon: mark.all ? 'eye-off' : 'circle-check', onSelect: mark.run },
      ...menus.rescrapeShow(group.episodes.map((e) => e.item)),
    ]);
  const art = group.meta.backdropUrl;
  return (
    <div
      role="button"
      tabIndex={0}
      onClick={onOpen}
      onKeyDown={(e) => e.key === 'Enter' && onOpen()}
      onContextMenu={onContextMenu}
      className="anim-item ease-ui group flex h-[60px] items-center gap-3.5 rounded-[12px] px-2.5 hover:bg-[var(--row-hover)]"
      style={{ '--i': index } as React.CSSProperties}
    >
      <div className="relative h-[44px] w-[78px] shrink-0 overflow-hidden rounded-[7px]" style={{ boxShadow: 'inset 0 0 0 0.5px var(--line)' }}>
        {art ? <img src={art} alt="" draggable={false} loading="lazy" className="h-full w-full object-cover" /> : <Art item={{ ...show, backdropUrl: undefined }} aspect="wide" bare />}
        <span className="absolute right-1 bottom-1 inline-flex h-[16px] min-w-[16px] items-center justify-center rounded-full px-1 text-[10px] font-bold text-white" style={{ background: 'rgba(12,13,16,0.65)' }}>
          {n}
        </span>
      </div>
      <div className="min-w-0 flex-1">
        <div className="t-base truncate font-medium">{show.title}</div>
        <div className="t-xs t-num truncate" style={{ color: 'var(--ink-3)' }}>
          {sub}
        </div>
      </div>
      <span className="t-xs shrink-0" style={{ color: 'var(--ink-3)' }}>
        {nextLabel}
      </span>
      <button
        type="button"
        aria-label={nextLabel}
        onClick={(e) => {
          e.stopPropagation();
          playNext();
        }}
        className="row-play flex h-8 w-8 shrink-0 items-center justify-center rounded-full"
        style={{ background: 'var(--accent)', color: 'var(--accent-fg)' }}
      >
        <Icon name="play" size={15} still />
      </button>
    </div>
  );
};

/* ---------- The page ---------- */

const PAD = 40;

export const LocalSeriesPage: React.FC<{ group: LocalSeriesGroup; onBack: () => void }> = ({ group, onBack }) => {
  const t = useT();
  // The episode's own page opens over this one (and is immersive itself).
  const episodeOpen = Boolean(useLocalDetail());
  useImmersive(!episodeOpen);
  const { playItem, history } = useApp();
  const st = useSeriesState(group);
  const mark = useMarkAll(group, st.done);
  const show = useMemo(() => showItem(group), [group]);
  const m = group.meta;
  const [heroLoaded, setHeroLoaded] = useState(false);

  const seasons = useMemo(
    () =>
      [...new Set(group.episodes.map((e) => e.meta.season ?? 0))].sort((a, b) => {
        if (a === b) return 0;
        if (a === 0) return 1; // Specials (Season 0) appear after numbered seasons.
        if (b === 0) return -1;
        return a - b;
      }),
    [group],
  );
  const extras = group.extras ?? [];
  const nextEp = group.episodes[st.next] ?? group.episodes[0] ?? extras[0];
  const [tab, setTab] = useState<number | 'extras'>(() => (group.episodes.length > 0 ? nextEp.meta.season ?? seasons[0] : 'extras'));
  useEffect(() => {
    if (tab === 'extras') {
      if (extras.length === 0 && seasons.length > 0) setTab(seasons[0]);
    } else if (!seasons.includes(tab)) {
      setTab(seasons.length > 0 ? seasons[0] : 'extras');
    }
  }, [seasons, extras.length, tab]);
  const showingExtras = tab === 'extras';
  const shown = showingExtras
    ? extras.map((e, i) => ({ ...e, i, prog: 0 }))
    : group.episodes.map((e, i) => ({ ...e, i, prog: st.progress[i] ?? 0 })).filter((e) => (e.meta.season ?? 0) === tab);
  const { servers } = useApp();
  const downloadable = shown.filter((e) => canDownload(e.item, servers));

  useBack(onBack);

  const title = show.title;
  const original = showsScrapedTitle() && m.originalTitle && m.originalTitle !== title ? m.originalTitle : '';
  // The match is the first episode's that has the show's details.
  const anchorItem = (group.episodes.find((e) => e.meta.backdropUrl === m.backdropUrl) ?? group.episodes[0] ?? extras[0]).item;
  const backdrop = useFullBackdrop(m.backdropUrl, metaKey(anchorItem));
  const [logo, logoFailed] = useLogo(m.logoUrl);
  const numberedSeasonCount = seasons.filter((s) => s > 0).length;
  const n = st.primaryTotal || group.episodes.length;
  const resumeAt = st.resume > 0 ? resumeSec({ ...nextEp.item, progress: st.resume }, history) : 0;
  const playNext = () => {
    registerFolderItems(primaryEpisodesOf(group).map((e) => e.item));
    playItem(withMeta(nextEp.item, nextEp.meta));
  };
  const nextCode = episodeCode(nextEp.meta) || nextEp.item.title;
  const playLabel = `${st.resume > 0 ? t('detail.series.continueEp', { code: nextCode }) : t('detail.series.playEp', { code: nextCode })}${resumeAt ? `\u3000${formatDuration(resumeAt)}` : ''}`;

  return (
    <div className="ms-detail detail-page anim-fade relative min-h-full">
      <StickyBack onBack={onBack} pad={PAD} />
      <div className="ms-backdrop" aria-hidden="true">
        {backdrop ? (
          <img src={backdrop} alt="" draggable={false} onLoad={() => setHeroLoaded(true)} className="detail-backdrop" data-loaded={heroLoaded || undefined} />
        ) : show.posterUrl ? (
          <img src={show.posterUrl} alt="" draggable={false} className="ms-backdrop-poster" />
        ) : (
          <PosterArt media={show} aspect="wide" bare className="h-full w-full opacity-60" />
        )}
        <div className="ms-backdrop-scrim" />
      </div>

      {/* Hero */}
      <div className="relative z-[1] flex flex-col" style={{ minHeight: 'min(66vh, 680px)', padding: `8px ${PAD}px 30px` }}>
        <div className="h-10" />
        <div className="flex-1" />
        <div className="max-w-[720px]">
          {logo ? (
            <>
              <img src={logo} onError={logoFailed} alt={title} draggable={false} className="detail-logo mb-3 max-h-[130px] max-w-[min(460px,80%)] object-contain object-left" />
              <div className="ms-names t-base mb-3.5 font-medium text-white/80">
                <CopyName text={title} />
                {original && <CopyName text={original} label={t('detail.copyOriginal')} className="text-white/55" />}
              </div>
            </>
          ) : (
            <>
              <h1 className="detail-title mb-2 text-[44px] leading-[1.08] font-semibold tracking-[-0.02em] text-white">
                <CopyName text={title} />
              </h1>
              {original ? (
                <div className="ms-names t-base mb-3.5 font-medium text-white/60">
                  <CopyName text={original} label={t('detail.copyOriginal')} />
                </div>
              ) : (
                <div className="mb-1.5" />
              )}
            </>
          )}
          <div className="t-base flex flex-wrap items-center gap-x-3.5 gap-y-1.5 text-white/80">
            {m.rating > 0 && (
              <span className="flex items-center gap-1 font-semibold text-white">
                <Icon name="star" size={14} still color="#f5c518" />
                {m.rating.toFixed(1)}
              </span>
            )}
            {m.year ? <span>{m.year}</span> : null}
            {m.officialRating && <span className="ms-rating-frame">{m.officialRating}</span>}
            <span>{[numberedSeasonCount > 1 ? t('detail.series.seasonsCount', { count: numberedSeasonCount }) : '', t('detail.series.episodesCount', { count: n })].filter(Boolean).join(' ')}</span>
            {m.genres.length > 0 && <span>{m.genres.slice(0, 3).join(t('common.listSep'))}</span>}
          </div>
          <div className="mt-6 flex items-center gap-2.5">
            <button type="button" className="resume-pill" onClick={playNext} data-kubai-trigger>
              {st.resume > 0 && <span className="resume-fill" style={{ transform: `scaleX(${st.resume})` }} />}
              <span className="relative flex items-center gap-2">
                <Icon name="play" size={17} still />
                {playLabel}
              </span>
            </button>
            {st.resume > 0 && <IconButton icon="rewind" label={t('detail.series.fromStartEp')} size="lg" className="detail-glass" onClick={() => playItem(withMeta(nextEp.item, nextEp.meta), { fromStart: true })} />}
            <IconButton icon="circle-check" label={mark.label} size="lg" className="detail-glass" on={mark.all} onClick={mark.run} />
            <IconButton icon="info" label={t('detail.series.epDetail')} size="lg" className="detail-glass" onClick={() => openLocalDetail(nextEp.item)} />
          </div>
        </div>
      </div>

      {/* Body */}
      <div className="relative z-[1] space-y-11" style={{ padding: `0 ${PAD}px 96px` }}>
        {(m.tagline || m.overview) && (
          <div className="min-w-0 max-w-[880px]">
            <Overview tagline={m.tagline} text={m.overview} />
          </div>
        )}
        <section>
          <div className="mb-4 flex flex-wrap items-center gap-2">
            {seasons.length > 1 || extras.length > 0 ? (
              <>
                {seasons.map((s) => {
                  const left = group.episodes.filter((e, i) => (e.meta.season ?? 0) === s && st.progress[i] < DONE).length;
                  return (
                    <button key={s} type="button" className="season-pill" data-on={tab === s || undefined} onClick={() => setTab(s)}>
                      {s > 0 ? t('detail.series.seasonN', { n: s }) : t('detail.series.specials')}
                      {left > 0 && <span className="season-count">{left}</span>}
                    </button>
                  );
                })}
                {extras.length > 0 && (
                  <button type="button" className="season-pill" data-on={showingExtras || undefined} onClick={() => setTab('extras')}>
                    {t('detail.series.extrasTab')}
                    <span className="season-count">{extras.length}</span>
                  </button>
                )}
              </>
            ) : (
              <h2 className="t-lg mr-1 font-semibold">{typeof tab === 'number' && tab > 0 ? t('detail.series.seasonN', { n: tab }) : t('detail.series.episodesHeading')}</h2>
            )}
            <span className="t-xs t-num ml-1" style={{ color: 'var(--ink-3)' }}>
              {showingExtras
                ? t('detail.series.extrasCount', { count: shown.length })
                : t('detail.series.watchedOf', { done: shown.filter((e) => e.prog >= DONE).length, total: shown.length })}
            </span>
            {downloadable.length > 0 && (
              <div className="ml-auto">
                <SeasonDownloads eps={downloadable.map((e) => ({ k: e.item, req: () => requestFromItem(withMeta(e.item, e.meta)), watched: e.prog >= DONE }))} />
              </div>
            )}
          </div>
          {!showingExtras && (group.conflictCount ?? 0) > 0 && (
            <div className="mb-3 flex items-center gap-2 rounded-[12px] px-3.5 py-2" style={{ background: 'var(--warn-soft)', color: 'var(--warn)' }}>
              <Icon name="circle-alert" size={15} still />
              <span className="t-xs font-medium">{t('detail.series.conflictBanner', { count: group.conflictCount! })}</span>
            </div>
          )}
          <div className="space-y-1.5">
            {shown.map((e, k) => (
              <EpisodeRow
                key={e.item.path}
                item={e.item}
                seed={e.meta}
                progress={e.prog}
                index={k}
                downloadable={canDownload(e.item, servers)}
                conflict={!showingExtras && Boolean(group.conflicts?.has(e.item.path))}
                onBeforePlay={() => registerFolderItems(shown.map((x) => x.item))}
              />
            ))}
          </div>
        </section>
        <Stills bleed={PAD} of={{ serverId: anchorItem.serverId, path: anchorItem.path, key: metaKey(anchorItem), show: true }} />
      </div>
    </div>
  );
};

const EpisodeRow: React.FC<{ item: MediaItem; seed: MetaView; progress: number; index: number; downloadable?: boolean; conflict?: boolean; onBeforePlay?: () => void }> = ({
  item: raw,
  seed,
  progress,
  index,
  downloadable,
  conflict,
  onBeforePlay,
}) => {
  const t = useT();
  const { playItem } = useApp();
  const menu = useContextMenu();
  const menus = useItemMenus();
  // Follows later changes (a match corrected from this row's menu), preserving
  // authoritative Season 0 from seed when not overridden.
  const live = useMeta(raw);
  const m = live ? { ...live, season: seed.season ?? live.season, episode: seed.episode || live.episode } : seed;
  const scraped = showsScrapedTitle();
  const item = withMeta(raw, m);
  const open = () => openLocalDetail(raw);
  const img = m.stillUrl || m.backdropUrl;
  const dur = item.durationSec || (m.runtimeMin ? m.runtimeMin * 60 : 0);
  const done = progress >= DONE;
  const partial = progress > 0.02 && !done;
  const name = (scraped && m.episodeTitle) || ownTitle(raw);
  const overview = scraped ? m.episodeOverview : '';
  const code = episodeCode(m);
  return (
    <div
      role="button"
      tabIndex={0}
      onClick={open}
      onKeyDown={(e) => e.key === 'Enter' && open()}
      onContextMenu={(e) => menu.open(e, () => menus.media(item))}
      className="episode-row anim-item group flex gap-4 rounded-[16px] p-2.5"
      style={{ '--i': Math.min(index, 12) } as React.CSSProperties}
    >
      <div className="relative aspect-video w-[200px] shrink-0 overflow-hidden rounded-[12px]" style={{ background: 'var(--bg-sunken)' }}>
        {img ? <img src={img} alt="" draggable={false} loading="lazy" className="h-full w-full object-cover" /> : <PosterArt media={item} aspect="wide" bare />}
        <div className="pointer-events-none absolute inset-0 flex items-center justify-center opacity-0 transition-opacity group-hover:opacity-100" style={{ background: 'rgba(0,0,0,0.25)' }}>
          <button
            type="button"
            aria-label={t('common.play')}
            data-tip={t('common.play')}
            className="pointer-events-auto flex h-10 w-10 items-center justify-center rounded-full"
            style={{ background: 'var(--accent)', color: 'var(--accent-fg)' }}
            onClick={(e) => {
              e.stopPropagation();
              onBeforePlay?.();
              playItem(item);
            }}
          >
            <Icon name="play" size={18} still />
          </button>
        </div>
        {partial && (
          <div className="absolute inset-x-2 bottom-2 h-[3px] overflow-hidden rounded-full bg-white/30">
            <div className="h-full rounded-full bg-white" style={{ width: `${Math.round(progress * 100)}%` }} />
          </div>
        )}
      </div>
      <div className="min-w-0 flex-1 py-1">
        <div className="flex items-center gap-2">
          <span className="t-base truncate font-semibold" title={name}>
            {scraped && m.episode ? `${m.episode}. ` : ''}
            {name}
          </span>
          {conflict && (
            <span className="inline-flex h-[18px] shrink-0 items-center rounded-[5px] px-1.5 text-[10px] font-semibold" style={{ background: 'var(--warn-soft)', color: 'var(--warn)' }}>
              {t('detail.series.conflictTag')}
            </span>
          )}
          {done && (
            <span className="shrink-0" style={{ color: 'var(--ok)' }} data-tip={t('detail.series.watched')}>
              <Glyph name="check" size={14} strokeWidth={2.6} />
            </span>
          )}
        </div>
        <div className="t-xs t-num mt-0.5 flex gap-3" style={{ color: 'var(--ink-3)' }}>
          {code && <span>{code}</span>}
          {dur > 0 && <span>{formatDuration(dur)}</span>}
          {partial && dur > 0 && <span>{t('detail.remaining', { time: formatDuration(Math.max(0, dur * (1 - progress))) })}</span>}
        </div>
        {overview && (
          <p className="t-xs mt-1.5 line-clamp-2 leading-[1.6]" style={{ color: 'var(--ink-2)' }}>
            {overview}
          </p>
        )}
      </div>
      {downloadable && (
        <div className="flex shrink-0 items-center pr-1">
          <DownloadButton k={raw} request={() => requestFromItem(item)} size="sm" tone="ghost" tipSide="left" />
        </div>
      )}
    </div>
  );
};
