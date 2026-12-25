import { useEffect, useLayoutEffect, useState } from 'react';

/** The app says the page is drawn without a graphics card (Linux), where
 * frosted panels would let what is behind them through unblurred. */
const plain = typeof location !== 'undefined' && new URLSearchParams(location.search).get('glass') === '0';

/**
 * 关闭模糊 (Settings → 外观): every blur in the app turned off for slower
 * PCs. The page's root carries `data-blur="off"`; CSS swaps each frosted
 * material for a solid one, and the player stops asking mpv to blur the
 * picture under its islands.
 */
export function applyBlurOff(off: boolean): void {
  const root = document.documentElement;
  if (off || plain) root.setAttribute('data-blur', 'off');
  else root.removeAttribute('data-blur');
}

export function blurIsOff(): boolean {
  return document.documentElement.getAttribute('data-blur') === 'off';
}

/** Follows the setting as it changes. */
export function useBlurOff(): boolean {
  const [off, setOff] = useState(blurIsOff);
  useEffect(() => {
    const mo = new MutationObserver(() => setOff(blurIsOff()));
    mo.observe(document.documentElement, { attributes: true, attributeFilter: ['data-blur'] });
    setOff(blurIsOff());
    return () => mo.disconnect();
  }, []);
  return off;
}

/**
 * 播放器毛玻璃: whether the picture is blurred under what floats over it.
 * Off (as it comes), and always for pictures, the plates are only darker:
 * nothing is measured, sent to mpv or drawn a second time. Each page of the
 * player says so on its root, for the CSS.
 */
export function usePlayerGlass(want: boolean): boolean {
  const blurOff = useBlurOff();
  const on = want && !blurOff;
  useLayoutEffect(() => {
    document.documentElement.setAttribute('data-player-glass', on ? 'on' : 'off');
  }, [on]);
  return on;
}
