import React from 'react';
import { useApp } from '../context/AppStore';
import { useT } from '../i18n';
import { desktopBridge, errorMessage } from '../lib/bridge';
import { nextShowEpisode, primaryShowEpisodes } from '../lib/localShowHelpers';
import { registerFolderItems } from '../lib/queue';
import { PlayOrb } from './MediaCard';
import { BackdropPosterFallback, PosterArt } from './PosterArt';
import { useWatchedMarks } from './watched';
import { Glyph } from './icons/Icon';
import { useContextMenu } from './ui/ContextMenu';
import type { LocalLibraryCard, MediaItem } from '../types/app';

export const LibraryShowCard: React.FC<{
  libraryId: string;
  card: LocalLibraryCard;
  index: number;
  wide: boolean;
  onOpen: () => void;
}> = React.memo(({ libraryId, card, index, wide, onOpen }) => {
  const tr = useT();
  const { playItem, history, showToast, isDesktop } = useApp();
  const { isWatched, setWatched } = useWatchedMarks();
  const menu = useContextMenu();
  const total = card.episodeCount ?? 0;
  const done = card.watchedCount ?? 0;
  const all = total > 0 && done >= total;
  const poster = card.posterUrl || card.sample?.posterUrl;
  const backdrop = card.backdropUrl || card.sample?.backdropUrl;

  const playNext = () => {
    if (!isDesktop) {
      if (card.sample) playItem(card.sample);
      return;
    }
    void desktopBridge
      .localLibraryShow(libraryId, card.key)
      .then((d) => {
        if (!d.episodes.length) return;
        const mainEps = primaryShowEpisodes(d.episodes);
        registerFolderItems(mainEps.map((e) => e.item));
        playItem(nextShowEpisode(d.episodes, isWatched, history));
      })
      .catch((e) => showToast(errorMessage(e)));
  };

  const toggleAllWatched = () => {
    if (!isDesktop) return;
    void desktopBridge
      .localLibraryShow(libraryId, card.key)
      .then((d) => {
        const targets = primaryShowEpisodes(d.episodes);
        if (targets.length) setWatched(targets.map((e) => e.item), !all);
      })
      .catch((e) => showToast(errorMessage(e)));
  };

  const onContextMenu = (e: React.MouseEvent) =>
    menu.open(e, () => [
      { label: tr('detail.series.viewAllEpisodes'), icon: 'tv', onSelect: onOpen },
      { label: tr('common.play'), icon: 'play', onSelect: playNext },
      { type: 'sep' },
      { label: all ? tr('detail.series.markAllUnwatched') : tr('detail.series.markAllWatched'), icon: all ? 'eye-off' : 'circle-check', onSelect: toggleAllWatched },
    ]);

  const hint = all ? tr('detail.series.allWatched') : done > 0 ? tr('detail.series.watchedCount', { count: done }) : '';
  const sub = [
    (card.seasonCount ?? 0) > 1 ? tr('detail.series.seasonsAndEpisodes', { seasons: card.seasonCount!, episodes: total }) : tr('detail.series.episodesCount', { count: total }),
    hint,
  ]
    .filter(Boolean)
    .join('\u3000');
  const animate = index < 18;

  return (
    <div
      className={`media-card ${animate ? 'anim-item ' : ''}group`}
      style={
        animate
          ? ({ '--i': Math.min(index, 12), ...(wide ? { containIntrinsicSize: 'auto 220px' } : undefined) } as React.CSSProperties)
          : wide
            ? ({ containIntrinsicSize: 'auto 220px' } as React.CSSProperties)
            : undefined
      }
      onContextMenu={onContextMenu}
    >
      <div
        role="button"
        tabIndex={0}
        aria-label={tr('detail.series.ariaLabel', { title: card.title, count: total })}
        onClick={onOpen}
        onKeyDown={(e) => e.key === 'Enter' && onOpen()}
        className={`media-frame relative ${wide ? 'aspect-video' : 'aspect-[2/3]'} w-full overflow-hidden`}
      >
        {wide ? (
          backdrop ? (
            <img src={backdrop} alt="" draggable={false} loading="lazy" decoding="async" className="media-art h-full w-full object-cover" />
          ) : poster ? (
            <BackdropPosterFallback src={poster} />
          ) : (
            <PosterArt media={{ ...(card.sample ?? ({} as MediaItem)), title: card.title, episodeLabel: undefined }} aspect="wide" className="media-art" />
          )
        ) : poster || backdrop ? (
          <img src={poster || backdrop} alt="" draggable={false} loading="lazy" decoding="async" className="media-art h-full w-full object-cover" />
        ) : (
          <PosterArt media={{ ...(card.sample ?? ({} as MediaItem)), title: card.title, episodeLabel: undefined }} aspect="poster" className="media-art" />
        )}
        <div className="media-scrim pointer-events-none absolute inset-0" />
        {total > 0 && (
          <span className={`ms-corner ${all ? 'ms-corner-done' : ''}`} style={all ? undefined : { background: 'rgba(12,13,16,0.6)', color: '#fff' }}>
            {all ? <Glyph name="check" size={11} strokeWidth={3} /> : total - done}
          </span>
        )}
        <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
          <PlayOrb size={wide ? 48 : undefined} onPlay={playNext} />
        </div>
      </div>
      <div className="mt-2.5 h-[42px] overflow-hidden px-0.5">
        <div className="t-base truncate font-medium" title={card.title}>
          {card.title}
        </div>
        <div className="t-xs t-num mt-0.5 truncate" style={{ color: 'var(--ink-3)' }}>
          {sub}
        </div>
      </div>
    </div>
  );
});

export default LibraryShowCard;
