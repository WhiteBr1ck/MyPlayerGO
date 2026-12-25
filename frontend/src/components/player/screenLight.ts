import { useEffect, useState } from 'react';
import { desktopBridge, getDesktopPlatform, type ScreenLight } from '../../lib/bridge';

/** The screen the player is on, asked again every second while on: the
 * window may move to another, HDR be switched, the screen change its mode. */
export function useScreenLight(on: boolean): ScreenLight | null {
  const [light, setLight] = useState<ScreenLight | null>(null);
  const ask = on && getDesktopPlatform() === 'windows';
  useEffect(() => {
    if (!ask) return;
    let live = true;
    let seen = '';
    const read = () => {
      if (document.hidden) return;
      void desktopBridge
        .playerDisplay()
        .then((d) => {
          const key = JSON.stringify(d);
          if (!live || key === seen) return;
          seen = key;
          setLight(d);
        })
        .catch(() => {});
    };
    read();
    const timer = window.setInterval(read, 1000);
    return () => {
      live = false;
      window.clearInterval(timer);
    };
  }, [ask]);
  return ask ? light : null;
}
