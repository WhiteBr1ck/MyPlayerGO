import React, { useCallback, useEffect, useLayoutEffect, useRef } from 'react';
import type { SongLyrics } from '../../lib/bridge';
import { useT } from '../../i18n';
import type { PlayerController } from './usePlayer';
import { useCurrentLine } from './lyrics';

/** How long the words stay where the user scrolled them. */
const HANDS_OFF = 4000;

/**
 * The song's words beside the record: the line being sung in ink, the
 * others faint. They follow the song; a click goes to a line, the wheel
 * looks around. Words without times just scroll.
 */
export const LyricsView: React.FC<{ ctl: PlayerController; lyrics: SongLyrics; still: boolean }> = ({ ctl, lyrics, still }) => {
  const tr = useT();
  const box = useRef<HTMLDivElement>(null);
  const touched = useRef(0);
  const back = useRef(0);
  const at = useCurrentLine(ctl.clock, lyrics);

  const follow = useCallback(
    (smooth: boolean) => {
      const el = box.current;
      const line = el?.querySelector<HTMLElement>('[data-now]') ?? el?.querySelector<HTMLElement>('.tt-line');
      if (!el || !line || !lyrics.synced) return;
      const top = line.offsetTop - el.clientHeight * 0.38 + Math.min(line.offsetHeight, el.clientHeight * 0.4) / 2;
      el.scrollTo({ top, behavior: smooth ? 'smooth' : 'instant' });
    },
    [lyrics],
  );
  useLayoutEffect(() => {
    touched.current = 0;
    if (box.current) box.current.scrollTop = 0;
    follow(false);
  }, [follow]);
  useEffect(() => {
    if (performance.now() - touched.current > HANDS_OFF || !touched.current) follow(!still);
  }, [at, follow, still]);
  // Another size of the window: the line stays in its place.
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const ro = new ResizeObserver(() => follow(false));
    ro.observe(el);
    return () => ro.disconnect();
  }, [follow]);
  useEffect(() => () => window.clearTimeout(back.current), []);

  const lookAround = () => {
    touched.current = performance.now();
    window.clearTimeout(back.current);
    back.current = window.setTimeout(() => {
      touched.current = 0;
      follow(!still);
    }, HANDS_OFF);
  };
  return (
    <div
      ref={box}
      className="tt-lyrics app-no-drag"
      data-synced={lyrics.synced || undefined}
      role="region"
      aria-label={tr('player.music.lyrics')}
      onWheel={(e) => {
        e.stopPropagation();
        lookAround();
      }}
      onDoubleClick={(e) => e.stopPropagation()}
    >
      {lyrics.lines.map((l, i) =>
        lyrics.synced ? (
          <button
            key={i}
            type="button"
            tabIndex={-1}
            className="tt-line"
            data-now={i === at || undefined}
            data-break={l.text ? undefined : true}
            onClick={() => {
              touched.current = 0;
              window.clearTimeout(back.current);
              ctl.seek(l.at);
            }}
          >
            {l.text || '♪'}
            {l.sub && <span className="tt-line-sub">{l.sub}</span>}
          </button>
        ) : (
          <p key={i} className="tt-line">
            {l.text}
          </p>
        ),
      )}
    </div>
  );
};
