import { useEffect, useRef, useState } from 'react';
import { desktopBridge, type LyricLine, type SongLyrics } from '../../lib/bridge';
import { MOCK_LYRICS } from '../../data/mockData';
import type { PlaybackClock, PlayerController } from './usePlayer';

/** Lines light up this much early: the eye is there when the voice comes. */
const LEAD = 0.2;

/** What is known of each song's words, for the button's answer. */
const known = new Map<string, SongLyrics>();

export function lyricsMissing(key: string): boolean {
  const l = known.get(key);
  return l !== undefined && l.lines.length === 0;
}

/** After this long without an answer the words give up their place. */
const HOLD_MS = 1500;

/** The playing song's words, or null (none, still looking, switched off),
 * and whether they have their place on the screen: from one song with words
 * to the next it stays, so the record doesn't swing out and back. */
export function useLyrics(ctl: PlayerController): { lyrics: SongLyrics | null; open: boolean } {
  const s = ctl.snap;
  const [got, setGot] = useState<SongLyrics | null>(null);
  const on = Boolean(s.audio) && !s.loading && ctl.prefs?.lyrics !== false;
  const key = s.path;
  useEffect(() => {
    if (!on || !key) return;
    if (ctl.kind === 'sim') {
      setGot(MOCK_LYRICS[ctl.music?.key ?? ''] ?? null);
      return;
    }
    let live = true;
    void desktopBridge
      .playerLyrics()
      .then((l) => {
        if (!live || l?.key !== key) return;
        known.set(key, l);
        setGot(l);
      })
      .catch(() => {});
    return () => {
      live = false;
    };
  }, [on, key, ctl.kind, ctl.music]);
  const lyrics = on && got && got.lines.length > 0 && (ctl.kind === 'sim' || got.key === key) ? got : null;
  const looking = ctl.prefs?.lyrics !== false && !lyrics && !lyricsMissing(key);
  const [late, setLate] = useState(false);
  useEffect(() => {
    setLate(false);
    if (!looking) return;
    const timer = window.setTimeout(() => setLate(true), HOLD_MS);
    return () => window.clearTimeout(timer);
  }, [looking, key]);
  const was = useRef(false);
  const open = Boolean(lyrics) || (was.current && looking && !late);
  useEffect(() => {
    was.current = open;
  }, [open]);
  return { lyrics, open };
}

/** An intro of this many seconds shows as a break. */
const INTRO = 5;

/** The words with the wait before the first line as a break of its own. */
export function withIntro(l: SongLyrics): SongLyrics {
  if (!l.synced || !l.lines.length || !l.lines[0].text || l.lines[0].at < INTRO) return l;
  return { ...l, lines: [{ at: 0, text: '' }, ...l.lines] };
}

/** The line sung at t, -1 before the first. */
export function lineAt(lines: LyricLine[], t: number): number {
  let lo = 0;
  let hi = lines.length;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if (lines[mid].at <= t) lo = mid + 1;
    else hi = mid;
  }
  return lo - 1;
}

/** The index of the line being sung. It sleeps from line to line. */
export function useCurrentLine(clock: PlaybackClock, l: SongLyrics): number {
  const [at, setAt] = useState(() => (l.synced ? lineAt(l.lines, clock.now() + LEAD) : -1));
  useEffect(() => {
    if (!l.synced) {
      setAt(-1);
      return;
    }
    let timer = 0;
    const tick = () => {
      window.clearTimeout(timer);
      const now = clock.now() + LEAD;
      const i = lineAt(l.lines, now);
      setAt(i);
      const next = l.lines[i + 1];
      if (clock.running && clock.rate > 0 && next) timer = window.setTimeout(tick, Math.max(16, ((next.at - now) / clock.rate) * 1000 + 4));
    };
    tick();
    const off = clock.subscribe(tick);
    return () => {
      window.clearTimeout(timer);
      off();
    };
  }, [clock, l]);
  return at;
}
