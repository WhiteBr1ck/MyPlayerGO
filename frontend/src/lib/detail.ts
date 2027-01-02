import { useContext, useEffect, useReducer } from 'react';
import type { LocalLibraryMoviePart, MediaItem } from '../types/app';
import { onForget, PageContext } from './pages';

/*
 * The detail page of a file on the user's own folders (a scraped film or
 * episode): any card can open it, and the page stage shows it over the page
 * that was open, which comes back as it was (scroll position too). Each kept
 * page has its own.
 */

const open = new Map<number, MediaItem>();
const openParts = new Map<number, LocalLibraryMoviePart[]>();
let shown = 0;
const listeners = new Set<() => void>();

function emit() {
  listeners.forEach((f) => f());
}

/** The page shown now, and those kept with it. */
export function setDetailPage(id: number, kept: number[]) {
  shown = id;
  for (const k of open.keys()) if (!kept.includes(k)) open.delete(k);
  for (const k of openParts.keys()) if (!kept.includes(k)) openParts.delete(k);
}

export function openLocalDetail(item: MediaItem, parts?: LocalLibraryMoviePart[]) {
  open.set(shown, item);
  if (parts && parts.length > 1) openParts.set(shown, parts);
  else openParts.delete(shown);
  emit();
}

export function closeLocalDetail() {
  const removedItem = open.delete(shown);
  const removedParts = openParts.delete(shown);
  if (removedItem || removedParts) emit();
}

onForget(() => {
  open.clear();
  openParts.clear();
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

/** Multi-disc parts attached to the currently open local movie detail page, if any. */
export function useLocalDetailParts(of?: number): LocalLibraryMoviePart[] | undefined {
  const on = useContext(PageContext);
  const page = of ?? on;
  const [, force] = useReducer((x: number) => x + 1, 0);
  useEffect(() => {
    listeners.add(force);
    return () => {
      listeners.delete(force);
    };
  }, []);
  return openParts.get(page);
}

/* ---------- Cross-page actor filter handoff (MediaDetail -> LocalLibraryView) ---------- */

const pendingActorFilter = new Map<string, string>();
const actorFilterListeners = new Set<(libraryId: string, actor: string) => void>();

export function requestLocalActorFilter(libraryId: string, actor: string) {
  const clean = actor.trim();
  if (!libraryId || !clean) return;
  pendingActorFilter.set(libraryId, clean);
  actorFilterListeners.forEach((fn) => fn(libraryId, clean));
}

export function consumePendingActorFilter(libraryId: string): string | null {
  const v = pendingActorFilter.get(libraryId) ?? null;
  if (v !== null) pendingActorFilter.delete(libraryId);
  return v;
}

export function subscribeActorFilter(fn: (libraryId: string, actor: string) => void): () => void {
  actorFilterListeners.add(fn);
  return () => {
    actorFilterListeners.delete(fn);
  };
}
