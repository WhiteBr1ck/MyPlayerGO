import React, { useEffect, useRef, useState } from 'react';
import { desktopBridge } from '../../lib/bridge';
import { useTicker, type PlayerController } from './usePlayer';
import './danmaku.css';
import { clockState, danmakuShows, DanmakuEngine, useDanmaku } from './danmaku';

/**
 * 弹幕 over the picture. Drawn by whichever page lies over it: the popup
 * layer while the player is windowed, the full-screen controls, or the
 * player's one page on macOS. Takes no mouse, lies under everything else.
 * title: the full-screen title shows; the comments fade out around it.
 */
export const DanmakuLayer: React.FC<{ ctl: PlayerController; top?: number; bottom?: number; title?: boolean }> = ({ ctl, top = 0, bottom = 0, title = false }) => {
  const st = useDanmaku();
  const box = useRef<HTMLDivElement | null>(null);
  const engine = useRef<DanmakuEngine | null>(null);
  const show = danmakuShows(st, ctl.snap.path) && !ctl.snap.reverse && !ctl.snap.audio;
  const rev = st?.rev ?? 0;
  const offset = useRef(0);
  offset.current = (st?.offsetMs ?? 0) / 1000;
  const style = st?.style;
  const styleKey = JSON.stringify(style ?? {});

  useEffect(() => {
    if (!show || !box.current) return;
    const e = new DanmakuEngine(box.current);
    engine.current = e;
    e.setStyle(style ?? {});
    let live = true;
    void desktopBridge
      .danmakuComments()
      .then((l) => live && e.setList(l))
      .catch(() => {});
    const ro = new ResizeObserver(() => e.resize());
    ro.observe(box.current);
    return () => {
      live = false;
      ro.disconnect();
      e.dispose();
      engine.current = null;
    };
    // The style is applied on its own below.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [show, rev]);
  useEffect(() => {
    engine.current?.setStyle(style ?? {});
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [styleKey]);
  // The bars and cards over the comments turn solid: text on text can't be
  // read, and mpv's blur under them is of the picture only.
  useEffect(() => {
    if (!show) return;
    document.documentElement.setAttribute('data-dm', '');
    return () => document.documentElement.removeAttribute('data-dm');
  }, [show]);
  useTicker(() => {
    const c = clockState(ctl.clock);
    engine.current?.tick(c.now - offset.current, c.running, c.rate);
  }, show);

  // The corner the title takes. Kept until the comments are back in it, then
  // the mask goes: it costs a little with every frame.
  const [corner, setCorner] = useState<{ w: number; h: number } | null>(null);
  useEffect(() => {
    if (!show) return;
    if (!title) {
      const timer = window.setTimeout(() => setCorner(null), 400);
      return () => window.clearTimeout(timer);
    }
    const el = document.querySelector<HTMLElement>('.fs-title');
    if (!el) return;
    const measure = () => {
      const r = el.getBoundingClientRect();
      const l = box.current?.getBoundingClientRect();
      if (l && r.width > 2) setCorner({ w: Math.round(r.right - l.left) + 16, h: Math.round(r.bottom - l.top) });
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  }, [show, title]);

  if (!show) return null;
  return <div ref={box} className="dm-layer" data-corner={corner ? (title ? 'clear' : 'back') : undefined} style={{ top, bottom, '--dm-w': `${corner?.w ?? 0}px`, '--dm-h': `${corner?.h ?? 0}px` } as React.CSSProperties} aria-hidden="true" />;
};
