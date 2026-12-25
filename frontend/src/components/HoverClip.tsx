import React, { useEffect, useRef, useState } from 'react';
import { useApp } from '../context/AppStore';
import { isLocalPath } from './menus';
import type { MediaItem } from '../types/app';
import { playablePath } from '../lib/servers';

/** The pointer rests this long before the preview is made ready, and before it shows. */
const ASK_MS = 350;
const SHOW_MS = 800;
/** How many parts a preview has (Go: clipParts). */
const PARTS = 4;

/**
 * 悬停预览: a film's preview over its artwork while the pointer rests on the
 * card (the .media-frame it is put in, right after the artwork). Its parts
 * come one after the other, each asked for while the one before plays.
 */
export const HoverClip: React.FC<{ item?: MediaItem | null }> = ({ item }) => {
  const { settings, gatewayBase, isDesktop } = useApp();
  const mode = settings.hoverPreview ?? '';
  const path = item ? playablePath(item) : '';
  const ok = Boolean(
    isDesktop && gatewayBase && item && path && mode && item.isRealFile !== false && item.kind !== 'music' && item.kind !== 'image' && !/\.iso$/i.test(path) && !item.hasBlurayMenu && (mode === 'all' || (isLocalPath(item.path, item.serverId) && !item.path.startsWith('\\\\'))),
  );
  const at = useRef<HTMLSpanElement>(null);
  const [on, setOn] = useState(false);
  useEffect(() => {
    const frame = ok ? at.current?.closest<HTMLElement>('.media-frame') : null;
    if (!frame) return;
    let timer = 0;
    const enter = () => {
      window.clearTimeout(timer);
      timer = window.setTimeout(() => setOn(true), ASK_MS);
    };
    const leave = () => {
      window.clearTimeout(timer);
      setOn(false);
    };
    // Going somewhere else ends it too: the card may stay under the pointer.
    frame.addEventListener('pointerenter', enter);
    frame.addEventListener('pointerleave', leave);
    frame.addEventListener('click', leave);
    window.addEventListener('blur', leave);
    // The card was made anew under a resting pointer (the library was read again).
    if (frame.matches(':hover') && document.hasFocus()) enter();
    return () => {
      leave();
      frame.removeEventListener('pointerenter', enter);
      frame.removeEventListener('pointerleave', leave);
      frame.removeEventListener('click', leave);
      window.removeEventListener('blur', leave);
    };
  }, [ok]);
  if (!ok || !item) return null;
  return (
    <>
      <span ref={at} hidden />
      <Parts key={path} on={on} src={(n) => `${gatewayBase}/thumb/clip?server=${encodeURIComponent(item.serverId)}&path=${encodeURIComponent(path)}&n=${n}`} />
    </>
  );
};

/** Two players taking turns: one shows a part, the other gets the next ready. */
const Parts: React.FC<{ on: boolean; src: (n: number) => string }> = ({ on, src }) => {
  const [mounted, setMounted] = useState(false);
  const [shown, setShown] = useState(false);
  const videos = [useRef<HTMLVideoElement>(null), useRef<HTMLVideoElement>(null)];
  const [front, setFront] = useState(-1);
  const srcRef = useRef(src);
  srcRef.current = src;
  useEffect(() => {
    if (on) {
      setMounted(true);
      return;
    }
    // Fades out, then lets go of what was being loaded.
    setShown(false);
    const timer = window.setTimeout(() => {
      setMounted(false);
      setFront(-1);
    }, 440);
    return () => window.clearTimeout(timer);
  }, [on]);
  useEffect(() => {
    if (!on || !mounted) return;
    const els = videos.map((v) => v.current!);
    const since = performance.now();
    const part = [0, 1];
    const ready = [false, false];
    const failed = new Set<number>();
    let live = true;
    let now = -1;
    let timer = 0;
    const play = (k: number) => {
      if (!live) return;
      now = k;
      els[k].currentTime = 0;
      void els[k].play().catch(() => {});
      setFront(k);
      setShown(true);
    };
    const load = (k: number, n: number) => {
      // Parts that can't be made are left out.
      let i = 0;
      while (failed.has(n % PARTS) && i++ < PARTS) n++;
      if (failed.size >= PARTS) return;
      part[k] = n % PARTS;
      ready[k] = false;
      els[k].src = srcRef.current(part[k]);
      els[k].load();
    };
    const off = els.map((el, k) => {
      const can = () => {
        if (ready[k]) return;
        ready[k] = true;
        if (now === -1 && (k === 0 || failed.has(0))) timer = window.setTimeout(() => play(k), Math.max(0, SHOW_MS - ASK_MS - (performance.now() - since)));
        else if (now === 1 - k && els[1 - k].ended) next(1 - k);
        if (k === 0 && part[0] === 0 && !els[1].src) load(1, 1);
      };
      const ended = () => next(k);
      const error = () => {
        if (!live || !el.getAttribute('src')) return;
        failed.add(part[k]);
        load(k, part[k] + 1);
        if (k === 0 && !els[1].src) load(1, 1);
      };
      el.addEventListener('canplaythrough', can);
      el.addEventListener('ended', ended);
      el.addEventListener('error', error);
      return () => {
        el.removeEventListener('canplaythrough', can);
        el.removeEventListener('ended', ended);
        el.removeEventListener('error', error);
      };
    });
    const next = (k: number) => {
      if (!live) return;
      const other = 1 - k;
      if (!ready[other]) return; // its last picture stays until the next part is there
      play(other);
      const after = part[other] + 1;
      window.setTimeout(() => live && load(k, after), 420);
    };
    load(0, 0);
    return () => {
      live = false;
      window.clearTimeout(timer);
      off.forEach((f) => f());
      els.forEach((el) => {
        el.pause();
        el.removeAttribute('src');
        el.load(); // ends the request, and with it what is being made
      });
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [on, mounted]);
  if (!mounted) return null;
  return (
    <div className="hover-clip" data-on={shown || undefined} aria-hidden="true">
      {videos.map((v, k) => (
        <video key={k} ref={v} muted playsInline preload="auto" disablePictureInPicture data-on={front === k || undefined} />
      ))}
    </div>
  );
};
