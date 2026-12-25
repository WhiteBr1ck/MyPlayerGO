import { useEffect, useRef } from 'react';

/**
 * Backspace, Alt+← (⌥← on a Mac) and the mouse's back button go back. Pages
 * and dialogs lie on one another; only the topmost one takes the key, so a
 * dialog closes before the page under it, and that before the page below.
 */
const layers: { back: () => void }[] = [];

/** What "back" does with nothing open: to the page before. */
let base: (() => boolean) | null = null;

export function useBaseBack(back: () => boolean) {
  useEffect(() => {
    base = back;
    if (!listening) {
      listening = true;
      listen();
    }
    return () => {
      base = null;
    };
  }, [back]);
}

let held = false;
/** While held, the keys go to whoever records them (设置 › 快捷键). */
export const holdBack = (on: boolean) => {
  held = on;
};

function goBack(e: Event) {
  const top = layers[layers.length - 1];
  if (held) return;
  if (!top) {
    if (!base?.()) return;
    e.preventDefault();
    e.stopImmediatePropagation();
    return;
  }
  e.preventDefault();
  e.stopImmediatePropagation();
  top.back();
}

function listen() {
  window.addEventListener(
    'keydown',
    (e) => {
      if (!(e.key === 'Backspace' && !e.ctrlKey && !e.metaKey && !e.altKey) && !(e.altKey && e.key === 'ArrowLeft')) return;
      const t = e.target as HTMLElement | null;
      if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.isContentEditable)) return;
      goBack(e);
    },
    true,
  );
  window.addEventListener('mouseup', (e) => e.button === 3 && goBack(e), true);
}

let listening = false;

/** Takes "back" while `on`: whoever came last is the topmost. */
export function useBack(back: () => void, on = true) {
  const cb = useRef(back);
  cb.current = back;
  useEffect(() => {
    if (!on) return;
    if (!listening) {
      listening = true;
      listen();
    }
    const layer = { back: () => cb.current() };
    layers.push(layer);
    return () => {
      layers.splice(layers.indexOf(layer), 1);
    };
  }, [on]);
}
