import React, { useEffect, useState } from 'react';
import { useT } from '../../i18n';
import { desktopBridge, onDesktopEvent } from '../../lib/bridge';
import { IconButton } from '../ui/Primitives';
import '../../styles/songs.css';

/** 收藏 of the song playing. */
export const SongHeart: React.FC<{ path: string }> = ({ path }) => {
  const t = useT();
  const [on, setOn] = useState(false);
  useEffect(() => {
    if (!desktopBridge.isDesktop()) return;
    let live = true;
    const read = () => void desktopBridge.playerSong().then((v) => live && setOn(v)).catch(() => {});
    read();
    const off = onDesktopEvent('myplayergo:songs', read);
    return () => {
      live = false;
      off();
    };
  }, [path]);
  return (
    <span className="song-heart" data-on={on || undefined}>
      <IconButton
        icon="heart"
        label={t(on ? 'detail.unfavorite' : 'detail.favorite')}
        on={on}
        onClick={() => {
          setOn(!on);
          if (desktopBridge.isDesktop()) void desktopBridge.playerSongSet(!on).catch(() => setOn(on));
        }}
      />
    </span>
  );
};
