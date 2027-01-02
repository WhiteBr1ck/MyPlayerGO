import React, { useEffect, useMemo, useState } from 'react';
import { useApp } from '../context/AppStore';
import { formatRuntime, t, useT } from '../i18n';
import { desktopBridge } from '../lib/bridge';
import { useBack } from '../lib/back';
import { requestLocalActorFilter, useLocalDetailParts } from '../lib/detail';
import { registerFolderItems } from '../lib/queue';
import { formatBytes, isMediaServerProtocol, playablePath } from '../lib/servers';
import { formatDuration } from '../data/mockData';
import { Glyph, Icon } from './icons/Icon';
import { IconButton } from './ui/Primitives';
import { StickyBack } from './ui/StickyBack';
import { useContextMenu } from './ui/ContextMenu';
import { useItemMenus } from './menus';
import { PosterArt } from './PosterArt';
import { qualityChips } from './MediaCard';
import { CopyName, MediaInfo, Overview } from './ms/MSPages';
import { useImmersive } from './ms/msCore';
import type { ItemDetail, MediaItem, MSSource, MSStream, ProbeResult } from '../types/app';
import { useFullBackdrop } from '../lib/backdrop';
import { useLogo } from '../lib/logo';
import { metaKey, metaToDetail, ownTitle, useMeta, withMeta } from '../lib/meta';
import { resumeSec, watchProgress } from '../lib/resume';
import { ticketable, useMakeTicket } from './ticket/TicketSheet';
import { sourceFromItem } from './ticket/ticketModel';
import { DownloadButton } from './DownloadControls';
import { OnlineSubsButton, OnlineSubsLine, OnlineSubsSheet, useOnlineSubs } from './OnlineSubs';
import { markable, useWatchedMarks } from './watched';
import { Stills } from './Stills';
import { canDownload, requestFromItem } from '../lib/downloads';

function runtime(sec: number): string {
  return formatRuntime(sec);
}

/** A probed file in the shape the media-server pages' 媒体信息 reads: its
 * own length, streams and sizes (which can differ from the scraped
 * edition's, an extended cut for instance). */
function probeToSources(item: MediaItem, p: ProbeResult): MSSource[] {
  const v = p.video;
  // The probe spells transfers in capitals ("PQ", "HLG").
  const tf = (v?.transfer || '').toLowerCase();
  const streams: MSStream[] = [];
  let idx = 0;
  for (const t of p.tracks) {
    if (t.type === 'video') {
      if (t.image) continue;
      const first = !streams.some((s) => s.type === 'Video');
      streams.push({
        type: 'Video',
        index: idx++,
        codec: t.codec,
        profile: t.profile || (first ? v?.profile : undefined),
        title: t.title || undefined,
        width: t.width || (first ? v?.width : undefined),
        height: t.height || (first ? v?.height : undefined),
        frameRate: t.fps || (first ? v?.fps : undefined),
        bitDepth: first && v?.pixelFormat ? (/10|p010/.test(v.pixelFormat) ? 10 : /12/.test(v.pixelFormat) ? 12 : 8) : undefined,
        // Jellyfin's spelling (bt2020), which the stream card expects.
        colorPrimaries: first && v?.primaries ? v.primaries.replace(/^bt\./i, 'bt') : undefined,
        colorTransfer: first ? (tf === 'pq' ? 'smpte2084' : tf === 'hlg' ? 'arib-std-b67' : v?.transfer) : undefined,
        videoRange: first ? (tf === 'pq' || tf === 'hlg' ? 'HDR' : 'SDR') : undefined,
        videoRangeType: first ? (v?.hdrFormat?.includes('HDR10+') ? 'HDR10Plus' : tf === 'hlg' ? 'HLG' : tf === 'pq' ? 'HDR10' : 'SDR') : undefined,
        dvProfile: (first ? v?.doviProfile : undefined) || t.doviProfile || undefined,
        isDefault: t.default,
      });
    } else if (t.type === 'audio') {
      streams.push({ type: 'Audio', index: idx++, codec: t.codec, profile: t.profile, title: t.title || undefined, language: t.lang || undefined, channels: t.channelCount, channelLayout: t.channels, sampleRate: t.sampleRate, isDefault: t.default, isForced: t.forced, isExternal: t.external });
    } else {
      streams.push({ type: 'Subtitle', index: idx++, codec: t.codec, title: t.title || undefined, language: t.lang || undefined, isDefault: t.default, isForced: t.forced, isExternal: t.external });
    }
  }
  return [{ id: item.id, name: item.title, path: item.path, container: p.format, size: p.sizeBytes || item.sizeBytes, bitrate: p.bitrateMbps ? p.bitrateMbps * 1_000_000 : undefined, streams }];
}

const sourceName = (s: string) => ({ tmdb: 'TMDB', bangumi: 'Bangumi', tvmaze: 'TVmaze', itunes: 'Apple TV', nfo: 'NFO', local: t('detail.sourceLocal'), custom: t('common.custom') }[s] ?? (/^x[0-9a-f]{10}$/.test(s) ? t('match.ownSource') : s));

/** The page's side padding (the same as a media server's detail pages). */
const PAD = 40;

/**
 * A film's page for a file on the user's own folders (scraped, or a media
 * server's item from the history): the same immersive layout as Jellyfin's
 * pages — the backdrop from the window's top edge, the logo or title with
 * the plain names to copy, one obvious 播放 / 继续播放, then the overview
 * with the short facts beside it, the cast and the file.
 */
export const MediaDetail: React.FC<{ item: MediaItem; onBack: () => void }> = ({ item: rawItem, onBack }) => {
  const t = useT();
  useImmersive();
  const detailParts = useLocalDetailParts();
  const parts = useMemo(
    () => (detailParts && detailParts.length > 1 && detailParts.some((p) => p.item.path === rawItem.path || p.item.id === rawItem.id) ? detailParts : undefined),
    [detailParts, rawItem.path, rawItem.id],
  );
  const { isDesktop, playItem, favoriteIds, toggleFavorite, openMediaInfo, servers, history, libraries, nav, setNav } = useApp();
  const { isWatched, setWatched } = useWatchedMarks();

  // Compute live per-disc status and cross-disc resume target for multi-CD movies.
  const partStates = useMemo(() => {
    if (!parts) return [];
    return parts.map((p) => {
      const done = isWatched(p.item);
      const prog = done ? 1 : watchProgress(p.item, history);
      const resumeAtSec = !done && prog > 0.02 && prog < 0.95 ? resumeSec(p.item, history) : 0;
      const h = history.find((x) => x.path === p.item.path || x.mediaId === p.item.id);
      return {
        watched: done,
        progress: prog,
        resumeAt: resumeAtSec,
        playedAt: h?.playedAt ?? p.playedAt ?? 0,
      };
    });
  }, [parts, isWatched, history]);

  const defaultPartIdx = useMemo(() => {
    if (!parts || partStates.length === 0) return 0;
    let bestInProg = -1;
    let bestPlayedAt = -1;
    let watchedCnt = 0;
    let lastWatched = -1;
    partStates.forEach((st, i) => {
      if (st.watched) {
        watchedCnt++;
        lastWatched = i;
      } else if (st.progress > 0.02 && st.progress < 0.95 && st.playedAt >= bestPlayedAt) {
        bestInProg = i;
        bestPlayedAt = st.playedAt;
      }
    });
    if (bestInProg >= 0) return bestInProg;
    if (watchedCnt > 0 && watchedCnt < parts.length) {
      for (let i = lastWatched + 1; i < parts.length; i++) if (!partStates[i].watched) return i;
      for (let i = 0; i < parts.length; i++) if (!partStates[i].watched) return i;
    }
    return 0;
  }, [parts, partStates]);

  const [selectedPart, setSelectedPart] = useState(0);
  useEffect(() => {
    setSelectedPart(defaultPartIdx);
    // Only reset disc selection when navigating to a different movie.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [rawItem.path, parts?.length]);

  const safePartIdx = parts ? Math.min(selectedPart, parts.length - 1) : 0;
  const activePart = parts ? parts[safePartIdx] : undefined;
  const activeRawItem = activePart ? activePart.item : rawItem;

  const scraped = useMeta(rawItem, { immediate: true });
  const item = withMeta(rawItem, scraped);
  const menu = useContextMenu();
  const menus = useItemMenus();
  const makeTicket = useMakeTicket();
  const [serverDetail, setServerDetail] = useState<ItemDetail | null>(null);
  const [heroLoaded, setHeroLoaded] = useState(false);
  const [allTags, setAllTags] = useState(false);
  const server = servers.find((s) => s.id === item.serverId);
  const isMediaServer = isMediaServerProtocol(server?.protocol);

  // Resolve the owning local library so clicking any actor avatar filters that library.
  const ownerLibraryId = useMemo(() => {
    if (isMediaServer) return '';
    if (nav.startsWith('library:')) return nav.slice('library:'.length);
    const norm = (s: string) => s.replace(/\\/g, '/').replace(/\/+$/, '').toLowerCase();
    const lp = rawItem.libraryPath ? norm(rawItem.libraryPath) : '';
    const fp = rawItem.path ? norm(rawItem.path) : '';
    let bestId = '';
    let bestLen = -1;
    for (const lib of libraries) {
      for (const f of lib.folders) {
        const nf = norm(f);
        if (!nf) continue;
        if ((lp && lp === nf) || (fp && (fp === nf || fp.startsWith(nf + '/')))) {
          if (nf.length > bestLen) {
            bestLen = nf.length;
            bestId = lib.id;
          }
        }
      }
    }
    return bestId;
  }, [isMediaServer, nav, libraries, rawItem.libraryPath, rawItem.path]);

  const openActorInLibrary = (actorName: string) => {
    if (!ownerLibraryId || !actorName.trim()) return;
    requestLocalActorFilter(ownerLibraryId, actorName.trim());
    onBack();
    if (nav !== `library:${ownerLibraryId}`) {
      setNav(`library:${ownerLibraryId}`);
    }
  };

  useEffect(() => {
    if (!isDesktop || !isMediaServer || !item.remoteId) return;
    let alive = true;
    desktopBridge
      .mediaServerDetail(item.serverId, item.remoteId)
      .then((r) => alive && setServerDetail(r))
      .catch(() => {});
    return () => {
      alive = false;
    };
  }, [isDesktop, isMediaServer, item.serverId, item.remoteId]);

  // The file itself (its real length and streams): a media server describes
  // its own; local files use ProbeMediaFast so .strm reads local -mediainfo.json
  // in <1ms without blocking on remote cloud URLs. For multi-CD movies, probes
  // whichever disc is currently selected.
  const [probe, setProbe] = useState<ProbeResult | null>(null);
  useEffect(() => {
    setProbe(null);
    setAllTags(false);
    if (!isDesktop || isMediaServer || !activeRawItem.isRealFile) return;
    let alive = true;
    desktopBridge
      .probeMediaFast(activeRawItem.serverId, playablePath(activeRawItem))
      .then((r) => {
        if (!alive) return;
        const hasInfo = Boolean(r && (r.durationSec > 0 || (r.tracks && r.tracks.length > 0) || r.video));
        setProbe(hasInfo ? r : null);
      })
      .catch(() => {});
    return () => {
      alive = false;
    };
  }, [isDesktop, isMediaServer, activeRawItem]);

  useBack(onBack);

  // A media server's details, else what was scraped for the file.
  const d = serverDetail ?? (scraped ? metaToDetail(scraped, ownTitle(rawItem)) : null);
  const backdrop = useFullBackdrop(d?.backdropUrl || item.backdropUrl, scraped && !serverDetail ? metaKey(rawItem) : undefined);
  const poster = d?.posterUrl || item.posterUrl;
  const [logo, logoFailed] = useLogo(d?.logoUrl || item.logoUrl);
  const activePartState = parts ? partStates[safePartIdx] : undefined;
  const watchedPartsCount = parts ? partStates.filter((s) => s.watched).length : 0;
  const at = activePartState ? activePartState.progress : watchProgress(item, history);
  const progress = !(activePartState?.watched) && at > 0.02 && at < 0.95 ? at : 0;
  const resumeAt = activePartState ? activePartState.resumeAt : progress > 0 ? resumeSec(item, history) : 0;
  const fav = parts ? parts.some((p) => favoriteIds.has(p.item.id)) : favoriteIds.has(item.id);
  const watched = parts ? watchedPartsCount >= parts.length : isWatched(rawItem);
  const chips = qualityChips(activeRawItem);
  const isEp = d?.type === 'Episode';
  const title = (isEp ? d?.seriesName : parts && parts.length > 1 && scraped?.source === 'local' ? rawItem.title : d?.name) || item.title;

  const playTarget = (idx = safePartIdx, opts?: { fromStart?: boolean; blurayMenu?: boolean }) => {
    if (parts && parts.length > 1) {
      const discItems = parts.map((p) => ({
        ...p.item,
        title: `${title} ${p.label}`,
        posterUrl: poster || p.item.posterUrl,
        backdropUrl: backdrop || p.item.backdropUrl,
        logoUrl: d?.logoUrl || item.logoUrl || p.item.logoUrl,
      }));
      registerFolderItems(discItems);
      playItem(discItems[Math.min(idx, discItems.length - 1)], opts);
      return;
    }
    playItem(item, opts);
  };

  const playButtonLabel = parts && activePart
    ? progress > 0
      ? resumeAt > 0
        ? t('detail.discs.resumeDisc', { label: activePart.label, time: formatDuration(resumeAt) })
        : t('detail.discs.continueDisc', { label: activePart.label })
      : watchedPartsCount > 0 && !activePartState?.watched
        ? t('detail.discs.continueDisc', { label: activePart.label })
        : t('detail.discs.playDisc', { label: activePart.label })
    : progress > 0
      ? resumeAt > 0
        ? t('detail.resumeAt', { time: formatDuration(resumeAt) })
        : t('menus.continuePlay')
      : t('common.play');
  const original = d?.originalTitle && d.originalTitle !== title ? d.originalTitle : '';
  const year = d?.year || item.year;
  const premiereDate = d?.premiereDate || '';
  const genres = d?.genres ?? [];
  const tags = d?.tags ?? [];
  const studios = d?.studios ?? [];
  const directors = scraped?.directors ?? [];
  const facts: [string, React.ReactNode, boolean?][] = [];
  if (genres.length) {
    facts.push([
      t('detail.genre'),
      <span className="flex flex-wrap gap-1.5">
        {genres.slice(0, 6).map((g) => (
          <span key={g} className="ms-chip">
            {g}
          </span>
        ))}
      </span>,
    ]);
  }
  if (premiereDate) {
    facts.push([isEp ? t('detail.premiere') : t('ms.factRelease'), premiereDate]);
  } else if (year) {
    facts.push([isEp ? t('detail.premiere') : t('detail.year'), String(year)]);
  }
  if (studios.length) {
    facts.push([t('ms.factStudio'), studios.slice(0, 3).join(t('common.listSep'))]);
  }
  if (directors.length) {
    facts.push([t('ms.factDirector'), directors.slice(0, 3).join(t('common.listSep'))]);
  }
  // The file's own length first; the scraped edition's beside it when they
  // differ (an extended cut).
  const fileSec = probe?.durationSec || item.durationSec;
  const metaSec = d?.runtimeSec ?? 0;
  if (fileSec || metaSec) {
    const differs = fileSec > 0 && metaSec > 0 && Math.abs(fileSec - metaSec) > 120;
    facts.push([t('detail.runtime'), differs ? t('detail.runtimeWithMeta', { file: runtime(fileSec), meta: runtime(metaSec) }) : runtime(fileSec || metaSec)]);
  }
  const disc = item.hasBlurayMenu || item.container === 'BDMV' || item.container === 'ISO';
  const subs = useOnlineSubs(
    rawItem.isRealFile && !disc
      ? {
          serverId: rawItem.serverId,
          path: rawItem.path,
          itemId: isMediaServer ? rawItem.remoteId ?? '' : '',
          file: (isMediaServer ? d?.sources?.[0]?.path : rawItem.path)?.split(/[\\/]/).pop() ?? '',
          title,
          originalTitle: original,
          year: year || 0,
          season: scraped?.season ?? 0,
          episode: scraped?.episode ?? 0,
          durationSec: fileSec || 0,
        }
      : null,
  );
  const inside = probe ? probe.tracks.filter((x) => x.type === 'sub').length : serverDetail?.sources?.[0]?.streams.filter((x) => x.type === 'Subtitle').length;
  if (scraped?.source) facts.push([t('detail.source'), scraped.sourceName || sourceName(scraped.source)]);
  if (tags.length) {
    facts.push([
      t('ms.factTags'),
      <span className="flex flex-wrap gap-1.5">
        {(allTags ? tags : tags.slice(0, 10)).map((tag) => (
          <span key={tag} className="ms-chip ms-chip-tag">
            {tag}
          </span>
        ))}
        {!allTags && tags.length > 10 && (
          <button type="button" className="ms-chip ms-chip-tag" onClick={() => setAllTags(true)}>
            +{tags.length - 10}
          </button>
        )}
      </span>,
      true,
    ]);
  }
  const size = item.sizeBytes ? formatBytes(item.sizeBytes) : item.fileSize && item.fileSize !== '-' ? item.fileSize : '';

  return (
    <div className="ms-detail detail-page anim-fade relative min-h-full">
      <StickyBack onBack={onBack} pad={PAD} />
      <div className="ms-backdrop" aria-hidden="true">
        {backdrop ? (
          <img src={backdrop} alt="" draggable={false} onLoad={() => setHeroLoaded(true)} className="detail-backdrop" data-loaded={heroLoaded || undefined} />
        ) : poster ? (
          <img src={poster} alt="" draggable={false} className="ms-backdrop-poster" />
        ) : (
          <PosterArt media={item} aspect="wide" bare className="h-full w-full opacity-60" />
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
          {isEp && (d?.episodeLabel || d?.name) && (
            <div className="t-xl mb-2 font-semibold text-white">
              {d?.episodeLabel}
              {d?.episodeLabel && d?.name ? ' ' : ''}
              {d?.name !== title ? d?.name : ''}
            </div>
          )}
          <div className="t-base flex flex-wrap items-center gap-x-3.5 gap-y-1.5 text-white/80">
            {d && d.rating > 0 && (
              <span className="flex items-center gap-1 font-semibold text-white">
                <Icon name="star" size={14} still color="#f5c518" />
                {d.rating.toFixed(1)}
              </span>
            )}
            {premiereDate ? <span>{premiereDate}</span> : year ? <span>{year}</span> : null}
            {d?.officialRating && <span className="ms-rating-frame">{d.officialRating}</span>}
            {(fileSec || metaSec) > 0 && <span>{runtime(fileSec || metaSec)}</span>}
            {genres.length > 0 && <span>{genres.slice(0, 3).join(t('common.listSep'))}</span>}
          </div>
          {chips.length > 0 && (
            <div className="mt-3.5 flex gap-1.5">
              {chips.map((c) => (
                <span key={c} className="inline-flex h-[22px] items-center rounded-[6px] px-2 text-[11px] font-bold tracking-[0.04em] text-white" style={{ background: 'rgba(255,255,255,0.14)', boxShadow: 'inset 0 0 0 0.5px rgba(255,255,255,0.22)' }}>
                  {c}
                </span>
              ))}
            </div>
          )}
          <div className="mt-6 flex items-center gap-2.5">
            <button type="button" className="resume-pill" onClick={() => playTarget(safePartIdx)} data-kubai-trigger>
              {progress > 0 && <span className="resume-fill" style={{ transform: `scaleX(${progress})` }} />}
              <span className="relative flex items-center gap-2">
                <Icon name="play" size={17} still />
                {playButtonLabel}
              </span>
            </button>
            {progress > 0 && <IconButton icon="rewind" label={t('detail.fromStart')} size="lg" className="detail-glass" onClick={() => playTarget(safePartIdx, { fromStart: true })} />}
            {(activeRawItem.hasBlurayMenu || activeRawItem.container === 'BDMV' || activeRawItem.container === 'ISO') && (
              <IconButton icon="disc" label={t('detail.openBlurayMenu')} size="lg" className="detail-glass" onClick={() => playTarget(safePartIdx, { blurayMenu: true })} />
            )}
            <IconButton icon="heart" label={fav ? t('detail.unfavorite') : t('detail.favorite')} size="lg" className="detail-glass" on={fav} onClick={() => toggleFavorite(item.id)} />
            {markable(activeRawItem) && (
              <IconButton
                icon="circle-check"
                label={parts ? (watched ? t('detail.discs.markAllUnwatched') : t('detail.discs.markAllWatched')) : watched ? t('ms.markUnplayed') : t('ms.markPlayed')}
                size="lg"
                className="detail-glass"
                on={watched}
                onClick={() => setWatched(parts ? parts.map((p) => p.item) : [rawItem], !watched)}
              />
            )}
            <IconButton icon="info" label={t('detail.mediaInfo')} size="lg" className="detail-glass" onClick={() => openMediaInfo({ title: activePart ? `${title} ${activePart.label}` : item.title, serverId: activeRawItem.serverId, path: playablePath(activeRawItem), display: activeRawItem.path })} />
            {ticketable(activeRawItem.path) && <IconButton icon="ticket" label={t('ticket.make')} size="lg" className="detail-glass" onClick={() => makeTicket(sourceFromItem(activeRawItem, history))} />}
            <OnlineSubsButton subs={subs} />
            {canDownload(activeRawItem, servers) && <DownloadButton k={activeRawItem} request={() => requestFromItem(activeRawItem)} className="detail-glass" />}
            <IconButton glyph="more" label={t('common.more')} size="lg" className="detail-glass" onClick={(e) => menu.openAt(e.currentTarget, () => menus.media(activeRawItem))} />
          </div>
          <OnlineSubsLine subs={subs} inside={inside} />
        </div>
      </div>

      {/* Body */}
      <div className="relative z-[1] space-y-11" style={{ padding: `0 ${PAD}px 96px` }}>
        {(d?.tagline || d?.overview) && facts.length > 0 ? (
          <div className="ms-detail-cols">
            <div className="min-w-0 max-w-[880px]">
              <Overview tagline={d?.tagline} text={d?.overview} />
            </div>
            <FactGrid rows={facts} side />
          </div>
        ) : (
          <>
            {(d?.tagline || d?.overview) && (
              <div className="min-w-0 max-w-[880px]">
                <Overview tagline={d?.tagline} text={d?.overview} />
              </div>
            )}
            {facts.length > 0 && <FactGrid rows={facts} />}
          </>
        )}
        {parts && parts.length > 1 && (
          <section>
            <div className="mb-3.5 flex flex-wrap items-center gap-2.5">
              <h2 className="t-lg font-semibold">{t('detail.discs.heading')}</h2>
              <span className="t-xs t-num" style={{ color: 'var(--ink-3)' }}>
                {t('detail.discs.watchedOf', { done: watchedPartsCount, total: parts.length })}
              </span>
            </div>
            <div className="mb-3 flex flex-wrap gap-2">
              {parts.map((p, idx) => {
                const st = partStates[idx];
                const active = idx === safePartIdx;
                return (
                  <button
                    key={p.item.path}
                    type="button"
                    className="season-pill"
                    data-on={active || undefined}
                    onClick={() => setSelectedPart(idx)}
                    onDoubleClick={() => playTarget(idx)}
                    onContextMenu={(e) => menu.open(e, () => menus.media(p.item))}
                  >
                    <span>{p.label}</span>
                    {st?.watched ? (
                      <span className="ml-1 inline-flex items-center" style={{ color: active ? 'currentColor' : 'var(--ok)' }}>
                        <Glyph name="check" size={12} strokeWidth={2.8} />
                      </span>
                    ) : st && st.progress > 0.02 && st.progress < 0.95 ? (
                      <span className="season-count">{Math.round(st.progress * 100)}%</span>
                    ) : null}
                  </button>
                );
              })}
            </div>
            <div className="card space-y-0.5 p-1.5">
              {parts.map((p, idx) => {
                const st = partStates[idx];
                const active = idx === safePartIdx;
                const fileName = p.item.path.split(/[\\/]/).pop() || p.label;
                return (
                  <div
                    key={p.item.path}
                    role="button"
                    tabIndex={0}
                    onClick={() => setSelectedPart(idx)}
                    onDoubleClick={() => playTarget(idx)}
                    onKeyDown={(e) => e.key === 'Enter' && playTarget(idx)}
                    onContextMenu={(e) => menu.open(e, () => menus.media(p.item))}
                    className="ease-ui group flex h-[50px] items-center gap-3 rounded-[10px] px-3 hover:bg-[var(--row-hover)]"
                    style={active ? { background: 'var(--accent-soft)' } : undefined}
                  >
                    <span
                      className="t-xs t-num inline-flex h-6 min-w-[46px] shrink-0 items-center justify-center rounded-[6px] px-2 font-semibold"
                      style={active ? { background: 'var(--accent)', color: 'var(--accent-fg)' } : { background: 'var(--ctl-base)', color: 'var(--ink-2)' }}
                    >
                      {p.label}
                    </span>
                    <div className="min-w-0 flex-1">
                      <div className="t-sm truncate font-medium" title={fileName}>
                        {fileName}
                      </div>
                      {st && !st.watched && st.progress > 0.02 && st.progress < 0.95 && (
                        <div className="mt-1 h-[3px] w-32 overflow-hidden rounded-full" style={{ background: 'var(--line)' }}>
                          <div className="h-full rounded-full" style={{ width: `${Math.round(st.progress * 100)}%`, background: 'var(--accent)' }} />
                        </div>
                      )}
                    </div>
                    {st?.watched ? (
                      <span className="t-xs flex shrink-0 items-center gap-1" style={{ color: 'var(--ok)' }}>
                        <Glyph name="check" size={13} strokeWidth={2.6} />
                        {t('detail.series.watched')}
                      </span>
                    ) : st && st.resumeAt > 0 ? (
                      <span className="t-xs t-num shrink-0" style={{ color: 'var(--ink-3)' }}>
                        {formatDuration(st.resumeAt)}
                      </span>
                    ) : null}
                    <button
                      type="button"
                      aria-label={t('detail.discs.playDisc', { label: p.label })}
                      onClick={(e) => {
                        e.stopPropagation();
                        setSelectedPart(idx);
                        playTarget(idx);
                      }}
                      className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full opacity-80 transition-opacity group-hover:opacity-100"
                      style={{ background: 'var(--accent)', color: 'var(--accent-fg)' }}
                    >
                      <Icon name="play" size={14} still />
                    </button>
                  </div>
                );
              })}
            </div>
          </section>
        )}
        {d && d.people.length > 0 && (
          <section>
            <h2 className="t-lg mb-3.5 font-semibold">{t('detail.castAndCrew')}</h2>
            <div className="flex gap-4 overflow-x-auto pb-2" style={{ scrollbarWidth: 'none' }}>
              {d.people.map((p, i) => {
                const clickable = Boolean(ownerLibraryId && p.name.trim());
                const inner = (
                  <>
                    <div
                      className={`mx-auto h-[88px] w-[88px] overflow-hidden rounded-full ${clickable ? 'ease-ui transition-transform group-hover:scale-[1.04]' : ''}`}
                      style={{ background: 'var(--bg-sunken)', boxShadow: 'inset 0 0 0 0.5px var(--line)' }}
                    >
                      {p.imageUrl ? (
                        <img src={p.imageUrl} alt="" loading="lazy" draggable={false} className="h-full w-full object-cover" style={{ objectPosition: 'center top' }} />
                      ) : (
                        <span className="flex h-full w-full items-center justify-center text-[22px] font-semibold" style={{ color: 'var(--ink-3)' }}>
                          {p.name.slice(0, 1)}
                        </span>
                      )}
                    </div>
                    <div className={`t-xs mt-2 truncate font-medium ${clickable ? 'ease-ui group-hover:text-[var(--accent-ink)]' : ''}`} title={p.name}>
                      {p.name}
                    </div>
                    <div className="t-xs truncate" style={{ color: 'var(--ink-3)' }} title={p.role}>
                      {p.role || (p.type === 'Director' ? t('detail.roleDirector') : p.type === 'Writer' ? t('detail.roleWriter') : '')}
                    </div>
                  </>
                );
                return clickable ? (
                  <button
                    key={`${p.name}-${i}`}
                    type="button"
                    data-tip={t('detail.filterByActor', { name: p.name })}
                    onClick={() => openActorInLibrary(p.name)}
                    className="anim-item group w-[100px] shrink-0 cursor-pointer text-center"
                    style={{ '--i': Math.min(i, 14) } as React.CSSProperties}
                  >
                    {inner}
                  </button>
                ) : (
                  <div key={`${p.name}-${i}`} className="anim-item w-[100px] shrink-0 text-center" style={{ '--i': Math.min(i, 14) } as React.CSSProperties}>
                    {inner}
                  </div>
                );
              })}
            </div>
          </section>
        )}
        <Stills
          bleed={PAD}
          of={
            isMediaServer
              ? serverDetail && { backdrops: serverDetail.backdrops, tmdbId: serverDetail.tmdbId, kind: serverDetail.type === 'Series' ? 'tv' : 'movie' }
              : rawItem.isRealFile
                ? { serverId: rawItem.serverId, path: rawItem.path, key: scraped ? metaKey(rawItem) : undefined, season: scraped?.season, episode: scraped?.episode }
                : null
          }
        />
        {probe && <MediaInfo d={{ sources: probeToSources(activeRawItem, probe) }} />}
        <section className="ms-facts">
          <div className="ms-fact ms-fact-wide">
            <div className="t-xs mb-1.5" style={{ color: 'var(--ink-3)' }}>
              {t('detail.path')}
            </div>
            <div className="t-xs min-w-0 break-all leading-[1.7]" style={{ color: 'var(--ink-2)' }}>
              {activeRawItem.path}
            </div>
          </div>
          {server && (
            <div className="ms-fact">
              <div className="t-xs mb-1.5" style={{ color: 'var(--ink-3)' }}>
                {t('detail.location')}
              </div>
              <div className="t-base">{server.name}</div>
            </div>
          )}
          {size && !probe && (
            <div className="ms-fact">
              <div className="t-xs mb-1.5" style={{ color: 'var(--ink-3)' }}>
                {t('detail.size')}
              </div>
              <div className="t-base t-num">{size}</div>
            </div>
          )}
        </section>
      </div>
      <OnlineSubsSheet subs={subs} onPlay={() => playItem(item)} />
    </div>
  );
};

const FactGrid: React.FC<{ rows: [string, React.ReactNode, boolean?][]; side?: boolean }> = ({ rows, side }) => (
  <section className={side ? 'ms-facts ms-facts-side' : 'ms-facts'}>
    {rows.map(([k, v, wide]) => (
      <div key={k} className={wide ? 'ms-fact ms-fact-wide' : 'ms-fact'}>
        <div className="t-xs mb-1.5" style={{ color: 'var(--ink-3)' }}>
          {k}
        </div>
        <div className="t-base min-w-0">{v}</div>
      </div>
    ))}
  </section>
);
