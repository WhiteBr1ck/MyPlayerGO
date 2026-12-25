import React, { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import type { SongLyrics } from '../../lib/bridge';
import { useT } from '../../i18n';
import type { PlaybackClock, PlayerController } from './usePlayer';
import { useCurrentLine, withIntro } from './lyrics';

/** How long the words stay where the user scrolled them. */
const HANDS_OFF = 4000;
/** Where the sung line rests, from the top. */
const REST = 0.36;
/** Each line after the sung one sets off this much later. */
const TRAIL_MS = 42;
/** From here on, a line is as faint and blurred as it gets. */
const FAR = 5;

/** A spring's way home, 1 → 0, a little past it and back: sampled, as the
 * browsers' own spring easing (linear()) is newer than some of theirs. */
const SPRING_MS = 1050;
const SPRING = (() => {
  const zeta = 0.82;
  const w = 8.6;
  const wd = w * Math.sqrt(1 - zeta * zeta);
  const n = 36;
  return Array.from({ length: n + 1 }, (_, i) => {
    const t = ((i / n) * SPRING_MS) / 1000;
    return i === n ? 0 : Math.exp(-zeta * w * t) * (Math.cos(wd * t) + ((zeta * w) / wd) * Math.sin(wd * t));
  });
})();

/** The three dots of a break: they light up one by one while it lasts. */
const Dots: React.FC<{ clock: PlaybackClock; from: number; to: number; playing: boolean }> = ({ clock, from, to, playing }) => {
  const [gone] = useState(() => Math.max(0, clock.now() - from));
  const rate = clock.rate || 1;
  const third = (to - from) / 3 / rate;
  return (
    <span className="tt-dots" data-paused={playing ? undefined : true} aria-hidden="true">
      {[0, 1, 2].map((k) => (
        <i key={k} style={{ animationDuration: `${third.toFixed(2)}s`, animationDelay: `${(k * third - gone / rate).toFixed(2)}s` }} />
      ))}
    </span>
  );
};

/**
 * The song's words beside the record, the way Apple Music shows them: the
 * line being sung in ink, the others smaller, fainter and more blurred the
 * further they are. When the song goes on, every line moves by itself on a
 * spring, those below a moment after the one above. A click goes to a line;
 * the wheel looks around, with every line sharp. Words without times scroll.
 *
 * The box scrolls at once; the lines are put back where they were and let
 * go (transforms only, on the compositor). The moves add up, so a line that
 * is still on its way takes the next one without a jolt.
 */
export const LyricsView: React.FC<{ ctl: PlayerController; lyrics: SongLyrics; still: boolean }> = ({ ctl, lyrics: given, still }) => {
  const tr = useT();
  const lyrics = useMemo(() => withIntro(given), [given]);
  const box = useRef<HTMLDivElement>(null);
  /** Each line's place in the box as it was last laid out. */
  const tops = useRef<number[]>([]);
  const back = useRef(0);
  const [browsing, setBrowsing] = useState(false);
  const at = useCurrentLine(ctl.clock, lyrics);

  const follow = useCallback(
    (animate: boolean) => {
      const el = box.current;
      if (!el || !lyrics.synced) return;
      const lines = Array.from(el.children) as HTMLElement[];
      const was = tops.current;
      const scrolled = el.scrollTop;
      const now = lines.map((l) => l.offsetTop);
      const heights = lines.map((l) => l.offsetHeight);
      tops.current = now;
      const i = Math.max(0, at);
      const h = el.clientHeight;
      el.scrollTop = now[i] - h * REST + Math.min(heights[i], h * 0.4) / 2;
      if (!animate || was.length !== now.length) return;
      const moved = el.scrollTop;
      const up = now[i] - moved < was[i] - scrolled; // the words go up, as when the song goes on
      lines.forEach((l, k) => {
        const from = was[k] - scrolled;
        const to = now[k] - moved;
        const d = Math.max(-h, Math.min(h, from - to));
        // Lines out of sight before and after needn't move.
        if (Math.abs(d) < 0.5 || !heights[k] || (Math.min(from, to) > h * 1.15 || Math.max(from, to) + heights[k] < -h * 0.15)) return;
        l.animate(
          SPRING.map((x) => ({ transform: `translateY(${(d * x).toFixed(2)}px)` })),
          { duration: SPRING_MS, delay: Math.min(9, Math.max(0, up ? k - i : i - k)) * TRAIL_MS, fill: 'backwards', composite: 'add' },
        );
      });
    },
    [lyrics, at],
  );
  const followRef = useRef(follow);
  followRef.current = follow;

  // Another song: its words are simply there.
  useLayoutEffect(() => {
    tops.current = [];
    setBrowsing(false);
    if (box.current) box.current.scrollTop = 0;
  }, [lyrics]);
  useLayoutEffect(() => {
    if (!browsing) follow(!still);
    else if (box.current) tops.current = Array.from(box.current.children, (l) => (l as HTMLElement).offsetTop);
  }, [follow, browsing, still]);
  // Another size of the window: the line stays in its place.
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    let first = true;
    const ro = new ResizeObserver(() => {
      if (!first) followRef.current(false);
      first = false;
    });
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  useEffect(() => () => window.clearTimeout(back.current), []);

  const lookAround = () => {
    setBrowsing(true);
    window.clearTimeout(back.current);
    back.current = window.setTimeout(() => setBrowsing(false), HANDS_OFF);
  };
  return (
    <div
      ref={box}
      className="tt-lyrics app-no-drag"
      data-synced={lyrics.synced || undefined}
      data-browsing={browsing || undefined}
      role="region"
      aria-label={tr('player.music.lyrics')}
      onWheel={(e) => {
        e.stopPropagation();
        if (lyrics.synced) lookAround();
      }}
      onDoubleClick={(e) => e.stopPropagation()}
    >
      {lyrics.lines.map((l, i) => {
        if (!lyrics.synced) {
          return (
            <p key={i} className="tt-line">
              {l.text}
            </p>
          );
        }
        const now = i === at;
        return (
          <button
            key={i}
            type="button"
            tabIndex={-1}
            className="tt-line"
            data-now={now || undefined}
            data-far={Math.min(FAR, Math.abs(i - Math.max(0, at)))}
            data-break={l.text ? undefined : true}
            onClick={() => {
              window.clearTimeout(back.current);
              setBrowsing(false);
              ctl.seek(l.at);
            }}
          >
            {l.text || (now && lyrics.lines[i + 1] && <Dots key={l.at} clock={ctl.clock} from={l.at} to={lyrics.lines[i + 1].at} playing={ctl.snap.playing} />)}
            {l.sub && <span className="tt-line-sub">{l.sub}</span>}
          </button>
        );
      })}
    </div>
  );
};
