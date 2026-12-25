import { useContext, useEffect, useReducer } from 'react';
import type { MediaItem } from '../types/app';
import { onForget, PageContext } from './pages';

/*
 * The detail page of a file on the user's own folders (a scraped film or
 * episode): any card can open it, and the page stage shows it over the page
 * that was open, which comes back as it was (scroll position too). Each kept
 * page has its own.
 */

const open = new Map<number, MediaItem>();
let shown = 0;
const listeners = new Set<() => void>();

function emit() {
  listeners.forEach((f) => f());
}

/** The page shown now, and those kept with it. */
export function setDetailPage(id: number, kept: number[]) {
  shown = id;
  for (const k of open.keys()) if (!kept.includes(k)) open.delete(k);
}

export function openLocalDetail(item: MediaItem) {
  open.set(shown, item);
  emit();
}

export function closeLocalDetail() {
  if (open.delete(shown)) emit();
}

onForget(() => {
  open.clear();
  emit();
});

/** The film page open over the page a component is on (or over the given one). */
export function useLocalDetail(of?: number): MediaItem | null {
  const on = useContext(PageContext);
  const page = of ?? on;
  const [, force] = useReducer((x: number) => x + 1, 0);
  useEffect(() => {
    listeners.add(force);
    return () => {
      listeners.delete(force);
    };
  }, []);
  return open.get(page) ?? null;
}
