import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { desktopBridge } from '../../lib/bridge';
import type { PlayerController } from './usePlayer';

/** Zooming glides to its aim with this time constant. */
const GLIDE_MS = 65;
/** As far as a picture grows: this many screen pixels for one of its own. */
const MAX_SCALE = 16;

export interface PictureView {
  /** Of the picture's own size, in percent. */
  percent: number;
  /** As it first showed: all of it, never larger than it is. */
  first: boolean;
  /** Larger than the window: it can be dragged. */
  loose: boolean;
  /** Zooms by powers of two, keeping what is at x, y (page pixels; the middle without them). */
  zoomBy: (steps: number, x?: number, y?: number) => void;
  /** Between the first size and its own (a small one: the window's). */
  toggle: (x?: number, y?: number) => void;
  reset: () => void;
  actual: () => void;
  /** Moves the picture by page pixels. */
  drag: (dx: number, dy: number) => void;
  turn: (dir: 1 | -1) => void;
}

interface Place {
  /** Powers of two over the first size. */
  z: number;
  /** The picture's middle from the window's, in parts of its size as shown. */
  x: number;
  y: number;
}

/** What stays under the pointer: where the pointer is (screen pixels from
 * the middle), and the picture's point there at its first size. */
interface Held {
  x: number;
  y: number;
  px: number;
  py: number;
}

const HOME: Place = { z: 0, x: 0, y: 0 };
const clamp = (v: number, lim: number) => Math.max(-lim, Math.min(lim, v));

/**
 * How a picture lies in the window. mpv draws it: this page keeps its zoom
 * and place and sends them, once a frame at most. box is the picture's part
 * of the page.
 */
export function usePictureView(ctl: PlayerController, box: () => DOMRect | null, on: boolean): PictureView {
  const s = ctl.snap;
  const ref = useRef({ now: { ...HOME }, aim: { ...HOME }, held: null as Held | null, turn: 0, raf: 0, last: 0, sent: '' });
  const [shown, setShown] = useState({ percent: 100, first: true, loose: false });
  const snap = useRef(s);
  snap.current = s;
  const boxRef = useRef(box);
  boxRef.current = box;

  /** The window and the picture at its first size, in screen pixels. */
  const measure = useCallback(() => {
    const r = boxRef.current();
    const { videoWidth: w, videoHeight: h, videoRotate = 0 } = snap.current;
    if (!r || r.width < 2 || r.height < 2 || !w || !h) return null;
    const dpr = window.devicePixelRatio || 1;
    const side = (videoRotate / 90) % 2 !== 0;
    const [pw, ph] = side ? [h, w] : [w, h];
    const W = r.width * dpr;
    const H = r.height * dpr;
    const fit = Math.min(W / pw, H / ph);
    const base = Math.min(1, fit);
    return { W, H, pw, ph, fit, base, dpr, cx: r.left + r.width / 2, cy: r.top + r.height / 2 };
  }, []);

  /** Keeps a place inside: no gap at a side the picture could fill. */
  const hold = useCallback((p: Place, m: NonNullable<ReturnType<typeof measure>>): Place => {
    const z = Math.max(0, Math.min(Math.log2(MAX_SCALE / m.base), p.z));
    const k = m.base * 2 ** z;
    const room = (win: number, own: number) => Math.max(0, (own * k - win) / 2 / (own * k));
    return { z, x: clamp(p.x, room(m.W, m.pw)), y: clamp(p.y, room(m.H, m.ph)) };
  }, []);

  const send = useCallback(() => {
    const { now, turn } = ref.current;
    const v = { zoom: Number(now.z.toFixed(4)), panX: Number(now.x.toFixed(5)), panY: Number(now.y.toFixed(5)), rotate: turn };
    const key = JSON.stringify(v);
    if (key !== ref.current.sent) {
      ref.current.sent = key;
      void desktopBridge.playerImageView(v).catch(() => {});
    }
    const m = measure();
    if (!m) return;
    const k = m.base * 2 ** now.z;
    const next = { percent: Math.round(k * 100), first: now.z < 0.01, loose: m.pw * k > m.W + 1 || m.ph * k > m.H + 1 };
    setShown((was) => (was.percent === next.percent && was.first === next.first && was.loose === next.loose ? was : next));
  }, [measure]);

  const run = useCallback(() => {
    const st = ref.current;
    if (st.raf) return;
    st.last = performance.now();
    const step = (t: number) => {
      const m = measure();
      if (!m) {
        st.raf = 0;
        return;
      }
      const f = 1 - Math.exp(-Math.max(1, t - st.last) / GLIDE_MS);
      st.last = t;
      const { now, aim } = st;
      let z = now.z + (aim.z - now.z) * f;
      const there = Math.abs(aim.z - z) < 0.003 && (st.held !== null || (Math.abs(aim.x - now.x) < 0.0008 && Math.abs(aim.y - now.y) < 0.0008));
      if (there) z = aim.z;
      if (st.held) {
        const k = 2 ** z;
        st.now = hold({ z, x: (st.held.x / k - st.held.px) / (m.pw * m.base), y: (st.held.y / k - st.held.py) / (m.ph * m.base) }, m);
      } else st.now = there ? { ...aim } : { z, x: now.x + (aim.x - now.x) * f, y: now.y + (aim.y - now.y) * f };
      if (there) st.aim = { ...st.now };
      st.raf = there ? 0 : requestAnimationFrame(step);
      send();
    };
    st.raf = requestAnimationFrame(step);
  }, [measure, hold, send]);

  const zoomTo = useCallback(
    (z: number, x?: number, y?: number) => {
      const m = measure();
      if (!m) return;
      const st = ref.current;
      const hx = x === undefined ? 0 : (x - m.cx) * m.dpr;
      const hy = y === undefined ? 0 : (y - m.cy) * m.dpr;
      // Another notch at the same spot goes on with the same point: narrower
      // than the window the picture stays in the middle, and what is under
      // the pointer then isn't what the hand began with.
      if (!st.raf || !st.held || Math.hypot(st.held.x - hx, st.held.y - hy) > 3) {
        const k = 2 ** st.now.z;
        st.held = { x: hx, y: hy, px: hx / k - st.now.x * m.pw * m.base, py: hy / k - st.now.y * m.ph * m.base };
      }
      st.aim = { ...st.aim, z: Math.max(0, Math.min(Math.log2(MAX_SCALE / m.base), z)) };
      run();
    },
    [measure, run],
  );

  const reset = useCallback(() => {
    ref.current.held = null;
    ref.current.aim = { ...HOME };
    run();
  }, [run]);

  const actual = useCallback(
    (x?: number, y?: number) => {
      const m = measure();
      if (m) zoomTo(Math.log2(1 / m.base), x, y);
    },
    [measure, zoomTo],
  );

  // Another picture lies plain (mpv's options are the file's own); full
  // screen is another window, and another page: as at first, still turned.
  const place = useCallback(() => {
    const st = ref.current;
    cancelAnimationFrame(st.raf);
    Object.assign(st, { now: { ...HOME }, aim: { ...HOME }, held: null, raf: 0, turn: snap.current.imageTurn ?? 0, sent: '' });
    send();
  }, [send]);
  const ready = on && !s.loading && s.videoWidth > 0;
  useEffect(() => {
    if (ready) place();
  }, [ready, s.path, ctl.win.fullscreen, place]);
  // The turn as mpv has it, and the window's size: the numbers follow.
  useEffect(() => {
    if (!ready) return;
    const again = () => {
      const m = measure();
      if (!m) return;
      ref.current.now = hold(ref.current.now, m);
      if (!ref.current.raf) ref.current.aim = { ...ref.current.now };
      send();
    };
    again();
    window.addEventListener('resize', again);
    return () => window.removeEventListener('resize', again);
  }, [ready, s.videoWidth, s.videoHeight, s.videoRotate, measure, hold, send]);
  useEffect(() => () => cancelAnimationFrame(ref.current.raf), []);

  return useMemo(
    () => ({
      ...shown,
      zoomBy: (steps, x, y) => zoomTo(ref.current.aim.z + steps, x, y),
      toggle: (x, y) => {
        const m = measure();
        if (!m) return;
        if (ref.current.aim.z > 0.01) reset();
        else if (m.base < 0.99) actual(x, y);
        else zoomTo(m.fit > 1.05 ? Math.log2(m.fit) : 1, x, y);
      },
      reset,
      actual: () => actual(),
      drag: (dx, dy) => {
        const m = measure();
        if (!m) return;
        const st = ref.current;
        const k = m.base * 2 ** st.now.z;
        cancelAnimationFrame(st.raf);
        st.now = hold({ z: st.now.z, x: st.now.x + (dx * m.dpr) / (m.pw * k), y: st.now.y + (dy * m.dpr) / (m.ph * k) }, m);
        st.aim = { ...st.now };
        st.held = null;
        st.raf = requestAnimationFrame(() => {
          st.raf = 0;
          send();
        });
      },
      turn: (dir) => {
        const st = ref.current;
        cancelAnimationFrame(st.raf);
        Object.assign(st, { now: { ...HOME }, aim: { ...HOME }, held: null, raf: 0, turn: (st.turn + dir + 4) % 4 });
        send();
      },
    }),
    [shown, zoomTo, reset, actual, measure, hold, send],
  );
}
