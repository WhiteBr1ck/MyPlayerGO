import { useSyncExternalStore } from 'react';
import type { PluginInfo } from '../types/app';
import { desktopBridge, isMyGoDesktop, onDesktopEvent } from './bridge';

/*
 * 插件: the third-party plugins as Go last sent them, in every window (null:
 * not known yet). A change made in any window comes back as an event.
 */

const NONE: PluginInfo[] = [];
let list: PluginInfo[] | null = isMyGoDesktop() ? null : NONE;
const subs = new Set<() => void>();

export function setPlugins(l: PluginInfo[] | null | undefined) {
  if (!l) return;
  list = l;
  subs.forEach((f) => f());
}

let asked: Promise<void> | null = null;

/** Asks for them once per window; resolves once they are known (or can't be). */
export function loadPlugins(): Promise<void> {
  if (!isMyGoDesktop()) return Promise.resolve();
  asked ??= desktopBridge
    .pluginList()
    .then((l) => {
      if (list === null) setPlugins(l ?? NONE);
    })
    .catch(() => {
      asked = null;
      if (list === null) setPlugins(NONE);
    });
  return asked;
}

if (isMyGoDesktop()) onDesktopEvent<PluginInfo[]>('myplayergo:plugins', setPlugins);

const subscribe = (f: () => void) => {
  void loadPlugins();
  subs.add(f);
  return () => {
    subs.delete(f);
  };
};

/** The plugins, live (null until they are known). */
export const usePlugins = () => useSyncExternalStore(subscribe, () => list);

/** The shaders to offer in the player: those of the plugins that are on. */
export const pluginShaders = (l: PluginInfo[] | null) => (l ?? NONE).filter((p) => p.enabled && !p.broken).flatMap((p) => p.shaders.map((shader) => ({ plugin: p, shader })));
