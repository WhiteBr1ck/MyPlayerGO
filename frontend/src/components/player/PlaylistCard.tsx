import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { useT } from '../../i18n';
import { desktopBridge } from '../../lib/bridge';
import { IMAGE, useMeta } from '../../lib/meta';
import { usePlaylist, type PlaylistItem } from '../../lib/playlist';
import type { MediaItem } from '../../types/app';
import { Glyph, Icon } from '../icons/Icon';
import { IconButton, Switch } from '../ui/Primitives';
import { fmtTime } from './Scrubber';
import './playlist.css';

const ROW = 46;
const ROW_AUDIO = 36;

/** What the scraper looks a file of the list up by. */
function metaItem(it: PlaylistItem, audio: boolean): MediaItem | null {
  if (audio || it.remoteId) return null;
  return { serverId: it.serverId, path: it.path, isRealFile: true, streamUrl: /^https?:/i.test(it.path) ? '/stream/webdav/' : undefined } as unknown as MediaItem;
}

const Bars: React.FC<{ on: boolean }> = ({ on }) => (
  <span className="pl-bars" data-on={on || undefined} aria-hidden="true">
    <i />
    <i />
    <i />
  </span>
);

const Row: React.FC<{ it: PlaylistItem; no?: number; audio: boolean; on: boolean; playing: boolean; onPlay: () => void; end?: React.ReactNode }> = ({ it, no, audio, on, playing, onPlay, end }) => {
  const [asked] = useState(() => metaItem(it, audio));
  const meta = useMeta(asked);
  const [bad, setBad] = useState('');
  const ep = meta?.kind === 'tv' && meta.episode ? meta : null;
  const title = ep ? ep.episodeTitle || ep.title : (meta?.title ?? it.title);
  const sub = ep ? `S${String(ep.season ?? 1).padStart(2, '0')}E${String(ep.episode).padStart(2, '0')}` : it.sub;
  // "01 Song" says its own number.
  const track = audio && !it.remoteId ? /^(\d{1,3})[\s._-]+(?=\S)/.exec(title) : null;
  const image = IMAGE.test(it.path.split('?')[0]);
  const thumb = meta?.stillUrl || meta?.backdropUrl || it.thumbUrl || '';
  const left = !it.watched && (it.progress ?? 0) > 0.02 ? it.progress! : 0;
  return (
    <button type="button" className="card-row pl-row" data-on={on || undefined} data-audio={audio || undefined} onClick={onPlay} title={it.title}>
      {audio ? (
        <span className="pl-no">{on ? <Bars on={playing} /> : track ? Number(track[1]) : no}</span>
      ) : (
        <span className="pl-thumb">
          {thumb && thumb !== bad ? <img src={thumb} alt="" draggable={false} loading="lazy" onError={() => setBad(thumb)} /> : <Icon name={image ? 'image' : 'film'} size={15} still />}
          {on && !image && (
            <span className="pl-now">
              <Bars on={playing} />
            </span>
          )}
          {left > 0 && (
            <span className="pl-left">
              <span style={{ width: `${Math.round(left * 100)}%` }} />
            </span>
          )}
        </span>
      )}
      <span className="min-w-0 flex-1">
        <span className="block truncate text-[13px] font-medium text-white">{track ? title.slice(track[0].length) : title}</span>
        {!audio && sub && <span className="block truncate text-[11.5px] text-white/55">{sub}</span>}
      </span>
      {end ?? (
        <span className="pl-end">
          {it.watched && !on && !audio ? <Glyph name="check" size={13} strokeWidth={2.4} /> : it.durationSec ? fmtTime(it.durationSec) : ''}
        </span>
      )}
    </button>
  );
};

/** The files put next: dragged by the grip into another order. */
const NextRows: React.FC<{ items: PlaylistItem[]; audio: boolean }> = ({ items, audio }) => {
  const tr = useT();
  const h = audio ? ROW_AUDIO : ROW;
  const [drag, setDrag] = useState<{ from: number; dy: number } | null>(null);
  const start = useRef(0);
  const to = drag ? Math.max(0, Math.min(items.length - 1, drag.from + Math.round(drag.dy / h))) : -1;
  const shift = (i: number) => {
    if (!drag || i === drag.from) return 0;
    if (drag.from < to && i > drag.from && i <= to) return -h;
    if (drag.from > to && i >= to && i < drag.from) return h;
    return 0;
  };
  const send = (places: number[]) => void desktopBridge.playlistSetNext(places).catch(() => {});
  const all = items.map((_, i) => i);
  const drop = () => {
    if (drag && to !== drag.from) {
      const p = [...all];
      p.splice(to, 0, ...p.splice(drag.from, 1));
      send(p);
    }
    setDrag(null);
  };
  return (
    <>
      {items.map((it, i) => (
        <div key={`${it.path}-${i}`} className="pl-next" data-drag={drag?.from === i || undefined} style={{ transform: `translateY(${drag?.from === i ? drag.dy : shift(i)}px)` }}>
          <Row
            it={it}
            no={i + 1}
            audio={audio}
            on={false}
            playing={false}
            onPlay={() => void desktopBridge.playlistPlay(i, true).catch(() => {})}
            end={
              <span className="flex shrink-0 items-center" onClick={(e) => e.stopPropagation()}>
                <span role="button" tabIndex={0} aria-label={tr('player.playlist.remove')} data-tip={tr('player.playlist.remove')} className="pl-tool" onClick={() => send(all.filter((x) => x !== i))}>
                  <Glyph name="x" size={12} strokeWidth={2} />
                </span>
                {items.length > 1 && (
                  <span
                    className="pl-tool pl-grip"
                    aria-hidden="true"
                    onPointerDown={(e) => {
                      e.preventDefault();
                      e.currentTarget.setPointerCapture(e.pointerId);
                      start.current = e.clientY;
                      setDrag({ from: i, dy: 0 });
                    }}
                    onPointerMove={(e) => drag && setDrag({ from: drag.from, dy: e.clientY - start.current })}
                    onPointerUp={drop}
                    onPointerCancel={() => setDrag(null)}
                  >
                    <svg width="14" height="14" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
                      <path d="M4.5 7.500h11M4.500 12.500h11" />
                    </svg>
                  </span>
                )}
              </span>
            }
          />
        </div>
      ))}
    </>
  );
};

/** 播放列表: what lies beside the file, and what was put next. */
export const PlaylistCard: React.FC<{ maxH: number; playing: boolean }> = ({ maxH, playing }) => {
  const tr = useT();
  const st = usePlaylist();
  const scroller = useRef<HTMLDivElement | null>(null);
  const list = useRef<HTMLDivElement | null>(null);
  const [view, setView] = useState({ from: 0, to: 30 });
  const audio = Boolean(st?.audio);
  const h = audio ? ROW_AUDIO : ROW;
  const n = st?.items.length ?? 0;
  const at = st?.current ?? -1;

  // Only the rows on screen are drawn: a folder may hold thousands.
  const look = () => {
    const box = scroller.current;
    if (!box || !list.current) return;
    const top = box.scrollTop - list.current.offsetTop;
    const from = Math.max(0, Math.floor(top / h) - 4);
    const to = Math.ceil((top + box.clientHeight) / h) + 4;
    setView((v) => (v.from === from && v.to === to ? v : { from, to }));
  };
  // Opens at the file that plays, and follows it to the next.
  useLayoutEffect(() => {
    const box = scroller.current;
    if (box && list.current && at >= 0) {
      const y = list.current.offsetTop + at * h;
      if (y < box.scrollTop + h || y > box.scrollTop + box.clientHeight - 2 * h) box.scrollTop = y - box.clientHeight / 2 + h / 2;
    }
    look();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [at, n, h, st?.next.length]);
  useEffect(() => {
    look();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [maxH]);

  if (!st) return null;
  const mode = (key: 'auto' | 'shuffle' | 'repeat', on: boolean, repeat = '') => void desktopBridge.playlistSetMode(key, on, repeat).catch(() => {});
  const repeatNext = st.repeat === '' ? 'all' : st.repeat === 'all' ? 'one' : '';
  const place = at >= 0 ? tr(audio ? 'player.playlist.songOf' : st.image ? 'player.playlist.pictureOf' : 'player.playlist.fileOf', { n: at + 1, count: n }) : n ? tr(audio ? 'player.playlist.songs' : 'player.playlist.files', { count: n }) : '';
  const step = (dir: number) => void desktopBridge.playlistStep(dir).catch(() => {});
  return (
    <div className="flex flex-col" style={{ maxHeight: maxH }}>
      <div className="flex h-[54px] shrink-0 items-center gap-0.5 pr-2 pl-4">
        <div className="min-w-0 flex-1">
          <div className="t-base truncate font-semibold text-white">{st.title || tr('player.playlist.title')}</div>
          {place && <div className="truncate text-[11.5px] text-white/55">{place}</div>}
        </div>
        {(st.hasPrev || st.hasNext) && (
          <>
            <IconButton icon="skip-back" label={tr('player.playlist.prev')} size="sm" disabled={!st.hasPrev} onClick={() => step(-1)} />
            <IconButton icon="skip-forward" label={tr('player.playlist.next')} size="sm" disabled={!st.hasNext} onClick={() => step(1)} />
          </>
        )}
        {audio ? (
          <>
            <IconButton icon="shuffle" label={tr('player.playlist.shuffle')} size="sm" on={st.shuffle} onClick={() => mode('shuffle', !st.shuffle)} />
            <IconButton
              icon={st.repeat === 'one' ? 'repeat-1' : 'repeat'}
              label={tr(st.repeat === 'one' ? 'player.playlist.repeatOne' : st.repeat === 'all' ? 'player.playlist.repeatAll' : 'player.playlist.repeatOff')}
              size="sm"
              on={st.repeat !== ''}
              onClick={() => mode('repeat', true, repeatNext)}
            />
          </>
        ) : st.image ? null : (
          <span className="ml-1.5 flex shrink-0 items-center gap-2 pr-1.5" data-tip={tr('player.playlist.autoHint')}>
            <span className="t-xs text-white/70">{tr('player.playlist.auto')}</span>
            <Switch darkSurface checked={st.auto} onChange={(on) => mode('auto', on)} ariaLabel={tr('player.playlist.auto')} />
          </span>
        )}
      </div>
      <div ref={scroller} className="scroll-area relative min-h-0 flex-1 px-1.5 pb-2" style={{ scrollbarGutter: 'auto' }} onScroll={look}>
        {st.playing && (
          <>
            <div className="pl-group">{tr('player.playlist.nowPlaying')}</div>
            <div className="pl-next">
              <Row it={st.playing} audio={audio} on playing={playing} onPlay={() => {}} />
            </div>
          </>
        )}
        {st.next.length > 0 && (
          <>
            <div className="pl-group">{tr('player.playlist.upNext')}</div>
            <NextRows items={st.next} audio={audio} />
          </>
        )}
        {n > 0 && (st.playing || st.next.length > 0) && <div className="pl-group">{st.title || tr('player.playlist.title')}</div>}
        <div ref={list} style={{ height: n * h, position: 'relative' }}>
          {st.items.slice(view.from, view.to).map((it, k) => {
            const i = view.from + k;
            return (
              <div key={`${i}-${it.path}`} style={{ position: 'absolute', left: 0, right: 0, top: i * h, height: h }}>
                <Row it={it} no={i + 1} audio={audio} on={i === at} playing={playing} onPlay={() => i !== at && void desktopBridge.playlistPlay(i, false).catch(() => {})} />
              </div>
            );
          })}
        </div>
        {!n && !st.next.length && !st.playing && <div className="t-xs px-2.5 py-3 text-white/55">{tr(st.loading ? 'player.playlist.loading' : 'player.playlist.empty')}</div>}
      </div>
    </div>
  );
};
