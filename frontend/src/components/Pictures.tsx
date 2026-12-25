import React, { useState } from 'react';
import { useApp } from '../context/AppStore';
import { dateTime, formatBytes } from '../lib/servers';
import { useItemMenus } from './menus';
import { useContextMenu } from './ui/ContextMenu';
import { Icon } from './icons/Icon';
import type { DirEntry } from '../types/app';

/** A small copy of a picture, fading in as it comes. */
const Thumb: React.FC<{ entry: DirEntry; mark: number }> = ({ entry, mark }) => {
  const [state, setState] = useState<'wait' | 'ok' | 'none'>('wait');
  return (
    <>
      {state !== 'ok' && (
        <span className="absolute inset-0 flex items-center justify-center" style={{ color: 'var(--ink-4)' }}>
          <Icon name="image" size={mark} still />
        </span>
      )}
      {entry.media?.posterUrl && state !== 'none' && (
        <img
          src={entry.media.posterUrl}
          alt=""
          draggable={false}
          loading="lazy"
          decoding="async"
          onLoad={() => setState('ok')}
          onError={() => setState('none')}
          className="media-art absolute inset-0 h-full w-full object-cover"
          style={{ opacity: state === 'ok' ? 1 : 0, transition: 'opacity 260ms var(--ease-out)' }}
        />
      )}
    </>
  );
};

/** A folder's pictures, open in the player: tiles close together (poster
 * view), or larger ones with their names (icon view). */
export const PictureGrid: React.FC<{ items: DirEntry[]; names: boolean; from: number }> = ({ items, names, from }) => {
  const { playItem } = useApp();
  const menu = useContextMenu();
  const menus = useItemMenus();
  return (
    <div className={`card-grid grid ${names ? 'gap-x-4 gap-y-5' : 'gap-2'}`} style={{ gridTemplateColumns: `repeat(auto-fill, minmax(${names ? 220 : 150}px, 1fr))` }}>
      {items.map((e, i) => (
        <div key={e.path} className="media-card anim-item group" data-picture style={{ '--i': from + i } as React.CSSProperties} onContextMenu={(ev) => menu.open(ev, () => menus.picture(e.media!))}>
          <div
            role="button"
            tabIndex={0}
            aria-label={e.name}
            data-tip={names ? undefined : e.name}
            onClick={() => playItem(e.media!)}
            onKeyDown={(ev) => ev.key === 'Enter' && playItem(e.media!)}
            className={`media-frame relative w-full overflow-hidden ${names ? 'aspect-[4/3]' : 'aspect-square'}`}
          >
            <Thumb entry={e} mark={26} />
          </div>
          {names && (
            <div className="mt-2 px-0.5">
              <div className="t-base truncate font-medium">{e.name}</div>
              <div className="t-xs t-num mt-0.5 truncate" style={{ color: 'var(--ink-3)' }}>
                {e.size ? formatBytes(e.size) : ' '}
              </div>
            </div>
          )}
        </div>
      ))}
    </div>
  );
};

/** One picture in the list view. */
export const PictureRow: React.FC<{ entry: DirEntry; index: number }> = ({ entry, index }) => {
  const { playItem } = useApp();
  const menu = useContextMenu();
  const menus = useItemMenus();
  const open = () => playItem(entry.media!);
  return (
    <div
      role="button"
      tabIndex={0}
      onClick={open}
      onKeyDown={(e) => e.key === 'Enter' && open()}
      onContextMenu={(ev) => menu.open(ev, () => menus.picture(entry.media!))}
      className="anim-item ease-ui group flex h-[60px] items-center gap-3.5 rounded-[12px] px-2.5 hover:bg-[var(--row-hover)]"
      style={{ '--i': index } as React.CSSProperties}
    >
      <div className="relative h-[44px] w-[78px] shrink-0 overflow-hidden rounded-[7px]" style={{ background: 'var(--bg-sunken)', boxShadow: 'inset 0 0 0 0.5px var(--line)' }}>
        <Thumb entry={entry} mark={16} />
      </div>
      <div className="min-w-0 flex-1">
        <div className="t-base truncate font-medium">{entry.name}</div>
        <div className="t-xs truncate" style={{ color: 'var(--ink-3)' }}>
          {dateTime(entry.modTime)}
        </div>
      </div>
      <span className="t-xs t-num shrink-0" style={{ color: 'var(--ink-3)' }}>
        {entry.size ? formatBytes(entry.size) : ''}
      </span>
    </div>
  );
};
