import type { HistoryEntry, LocalLibraryShowEpisode, MediaItem } from '../types/app';

export function primaryShowEpisodes(eps: LocalLibraryShowEpisode[]): LocalLibraryShowEpisode[] {
  const numbered = eps.filter((e) => e.season > 0);
  return numbered.length > 0 ? numbered : eps;
}

export function nextShowEpisode(
  eps: LocalLibraryShowEpisode[],
  isWatched: (m: MediaItem) => boolean,
  history: HistoryEntry[],
): MediaItem {
  const pool = primaryShowEpisodes(eps);
  const byPath = new Map(pool.map((e) => [e.item.path, e.item]));
  const partial = history
    .filter((h) => byPath.has(h.path) && h.durationSec > 0 && h.positionSec > h.durationSec * 0.02 && h.positionSec < h.durationSec * 0.95)
    .sort((a, b) => b.playedAt - a.playedAt)[0];
  if (partial) return byPath.get(partial.path)!;
  let last = -1;
  pool.forEach((e, i) => {
    if (isWatched(e.item)) last = i;
  });
  return pool[last + 1 < pool.length ? last + 1 : 0].item;
}
