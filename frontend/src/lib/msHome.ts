import { useEffect, useMemo, useRef, useState } from 'react';
import { desktopBridge, errorMessage } from './bridge';
import { onForget } from './pages';
import type { MSHome, MSShelf } from '../types/app';

/**
 * The home pages of the media servers, kept across visits. A page comes in
 * parts: the rows at the top first, then the newest items of the other
 * libraries, then how much each library holds. What is known already stays
 * until its new version is there.
 */
const homes = new Map<string, MSHome>();
const listeners = new Set<() => void>();
const loading = new Map<string, Promise<void>>();
/** The newest load of each server, and the newest of its rest: what an older
 * one brings late is dropped. */
const loads = new Map<string, number>();
const rests = new Map<string, number>();
/** When a server's rest (rows further down, sizes) was last asked for. */
const restAt = new Map<string, number>();
const REST_FOR = 5 * 60_000;
/** When a server's home came: coming back to it within a minute asks for nothing. */
const homeAt = new Map<string, number>();
const HOME_FOR = 60_000;

onForget(() => {
  // Loads on their way belong to the account left behind.
  for (const [id, n] of loads) loads.set(id, n + 1);
  for (const [id, n] of rests) rests.set(id, n + 1);
  [homes, loading, restAt, homeAt].forEach((m) => m.clear());
});

function put(id: string, h: MSHome) {
  homes.set(id, h);
  listeners.forEach((fn) => fn());
}

/** The rows of `latest` in the order of the libraries, without empty ones. */
function inOrder(h: MSHome, rows: Map<string, MSShelf>): MSShelf[] {
  return h.views.flatMap((v) => {
    const sh = rows.get(v.id);
    return sh?.items.length ? [sh] : [];
  });
}

const rowsOf = (h: MSHome) => new Map(h.latest.map((sh) => [sh.view.id, sh]));

/** The first part, with what the last version knows of the parts to come. */
function overOld(top: MSHome, old: MSHome | undefined): MSHome {
  if (!old) return top;
  const was = new Map(old.views.map((v) => [v.id, v]));
  const views = top.needCounts ? top.views.map((v) => ({ ...v, itemCount: was.get(v.id)?.itemCount, episodeCount: was.get(v.id)?.episodeCount })) : top.views;
  const rows = rowsOf(top);
  for (const sh of old.latest) if (top.pending.includes(sh.view.id)) rows.set(sh.view.id, sh);
  const h = { ...top, views };
  return { ...h, latest: inOrder(h, rows) };
}

async function loadRest(id: string, top: MSHome): Promise<void> {
  const rest = (rests.get(id) ?? 0) + 1;
  rests.set(id, rest);
  const current = () => (rests.get(id) === rest ? homes.get(id) : undefined);
  if (top.pending.length) {
    const lists = await desktopBridge.msLatest(id, top.pending);
    const h = current();
    if (!h) return;
    const rows = rowsOf(h);
    top.pending.forEach((vid, i) => {
      const view = h.views.find((v) => v.id === vid);
      if (view) rows.set(vid, { view, items: lists[i] ?? [] });
    });
    put(id, { ...h, latest: inOrder(h, rows) });
  }
  if (top.needCounts) {
    const counts = await desktopBridge.msViewCounts(id, top.views.map((v) => ({ id: v.id, type: v.collectionType ?? '', items: 0, episodes: 0, ok: false })));
    const h = current();
    if (!h) return;
    const by = new Map(counts.filter((c) => c.ok).map((c) => [c.id, c]));
    put(id, { ...h, views: h.views.map((v) => (by.has(v.id) ? { ...v, itemCount: by.get(v.id)!.items, episodeCount: by.get(v.id)!.episodes } : v)) });
  }
}

/** Loads a server's home; done once its first part is there. The rest follows,
 * unless it came within the last minutes (`all` asks for it anyway). */
export function loadHome(id: string, all = false): Promise<void> {
  const running = loading.get(id);
  if (running && !all) return running;
  if (!all && homes.has(id) && Date.now() - (homeAt.get(id) ?? 0) < HOME_FOR) return Promise.resolve();
  const load = (loads.get(id) ?? 0) + 1;
  loads.set(id, load);
  const run: Promise<void> = desktopBridge
    .msHome(id)
    .then((top) => {
      if (loads.get(id) !== load) return;
      homeAt.set(id, Date.now());
      put(id, overOld(top, homes.get(id)));
      if (!all && Date.now() - (restAt.get(id) ?? 0) < REST_FOR) return;
      restAt.set(id, Date.now());
      void loadRest(id, top).catch(() => restAt.delete(id));
    })
    .finally(() => {
      if (loading.get(id) === run) loading.delete(id);
    });
  loading.set(id, run);
  return run;
}

/** After something was played: only the rows that change with it. */
async function refreshContinue(id: string): Promise<void> {
  const was = loads.get(id);
  const rows = await desktopBridge.msContinue(id);
  const h = homes.get(id);
  if (h && loads.get(id) === was) put(id, { ...h, ...rows });
}

/** How long the server gets to take in the report of what was played. */
export const REPORT_MS = 1200;

/**
 * The homes of the servers `ids`, loaded on each visit; `after` changes when
 * something was played. `loading` lasts until every first part is there.
 */
export function useMSHomes(ids: string[], after: number, enabled = true) {
  const [, tick] = useState(0);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(0);
  const key = ids.join(',');
  const seen = useRef(after);

  useEffect(() => {
    const fn = () => tick((n) => n + 1);
    listeners.add(fn);
    return () => void listeners.delete(fn);
  }, []);

  const load = (all: boolean) => {
    for (const id of ids) {
      setBusy((n) => n + 1);
      loadHome(id, all)
        .then(() => setErrors((e) => ({ ...e, [id]: '' })))
        .catch((e) => setErrors((m) => ({ ...m, [id]: errorMessage(e) })))
        .finally(() => setBusy((n) => n - 1));
    }
  };
  useEffect(() => {
    if (enabled) load(false);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, enabled]);
  useEffect(() => {
    if (seen.current === after || !enabled) return;
    const timer = window.setTimeout(() => {
      seen.current = after;
      ids.forEach((id) => void refreshContinue(id).catch(() => {}));
    }, REPORT_MS);
    return () => window.clearTimeout(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, after, enabled]);

  const now = ids.map((id) => homes.get(id));
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const list = useMemo(() => now.filter((h): h is MSHome => Boolean(h)), [key, ...now]);
  return { homes: list, errors, loading: busy > 0, reload: () => load(true) };
}
