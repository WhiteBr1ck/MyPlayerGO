import React, { useState } from 'react';
import { useApp } from '../context/AppStore';
import { Button, EmptyState, IconButton, Segmented } from '../components/ui/Primitives';
import { useContextMenu } from '../components/ui/ContextMenu';
import { Glyph } from '../components/icons/Icon';
import { PosterCard } from '../components/MediaCard';
import { INITIAL_MEDIA, formatDuration } from '../data/mockData';
import { useT } from '../i18n';
import type { FavoriteSong } from '../types/app';
import '../styles/songs.css';

/** 收藏的音乐: one row is played, and the others follow. */
const SongList: React.FC<{ songs: FavoriteSong[] }> = ({ songs }) => {
  const tr = useT();
  const { playSongs, setSong } = useApp();
  const menu = useContextMenu();
  return (
    <div className="song-list">
      {songs.map((s, i) => (
        <div
          key={`${s.serverId}|${s.path}`}
          role="button"
          tabIndex={0}
          className="song-row anim-fade"
          onClick={() => playSongs(i)}
          onKeyDown={(e) => e.key === 'Enter' && e.target === e.currentTarget && playSongs(i)}
          onContextMenu={(e) =>
            menu.open(e, [
              { label: tr('common.play'), icon: 'play', onSelect: () => playSongs(i) },
              { label: tr('detail.unfavorite'), icon: 'heart', onSelect: () => setSong(s, false) },
            ])
          }
        >
          <span className="song-no t-num">
            <span>{i + 1}</span>
            <Glyph name="play" size={13} />
          </span>
          <span className="min-w-0 flex-[3]">
            <span className="t-base block truncate font-medium">{s.title}</span>
            {s.artist && (
              <span className="t-xs block truncate" style={{ color: 'var(--ink-3)' }}>
                {s.artist}
              </span>
            )}
          </span>
          <span className="t-sm min-w-0 flex-[2] truncate" style={{ color: 'var(--ink-2)' }}>
            {s.album}
          </span>
          <span className="song-heart" data-on>
            <IconButton
              icon="heart"
              size="sm"
              tone="ghost"
              on
              label={tr('detail.unfavorite')}
              onClick={(e) => {
                e.stopPropagation();
                setSong(s, false);
              }}
            />
          </span>
          <span className="t-xs t-num w-12 text-right" style={{ color: 'var(--ink-3)' }}>
            {s.durationSec ? formatDuration(s.durationSec) : ''}
          </span>
        </div>
      ))}
    </div>
  );
};

export const FavoritesView: React.FC = () => {
  const tr = useT();
  const { favoriteIds, media, songs, playSongs } = useApp();
  const items = [...favoriteIds]
    .map((id) => media.find((m) => m.id === id) ?? INITIAL_MEDIA.find((m) => m.id === id))
    .filter((m): m is NonNullable<typeof m> => Boolean(m));
  const [picked, setPicked] = useState<'films' | 'music'>('films');
  const tab = songs.length === 0 ? 'films' : items.length === 0 ? 'music' : picked;

  if (items.length === 0 && songs.length === 0) {
    return <EmptyState icon="heart" title={tr('favorites.emptyTitle')} description={tr('favorites.emptyDesc')} />;
  }
  return (
    <div className="px-6 pt-2 pb-12">
      <div className="mb-4 flex min-h-8 items-center gap-4">
        {items.length > 0 && songs.length > 0 && (
          <Segmented<'films' | 'music'>
            size="sm"
            value={tab}
            onChange={setPicked}
            options={[
              { value: 'films', label: tr('favorites.films') },
              { value: 'music', label: tr('favorites.music') },
            ]}
          />
        )}
        <span className="t-xs t-num" style={{ color: 'var(--ink-3)' }}>
          {tab === 'music' ? tr('favorites.songs', { count: songs.length }) : tr('favorites.count', { count: items.length })}
        </span>
        {tab === 'music' && (
          <Button size="sm" icon="play" className="ml-auto" onClick={() => playSongs(0)}>
            {tr('favorites.playAll')}
          </Button>
        )}
      </div>
      <div key={tab} className="anim-page">
        {tab === 'music' ? (
          <SongList songs={songs} />
        ) : (
          <div className="grid gap-x-4 gap-y-7" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(150px, 1fr))' }}>
            {items.map((m, i) => (
              <PosterCard key={m.id} item={m} index={i} />
            ))}
          </div>
        )}
      </div>
    </div>
  );
};
