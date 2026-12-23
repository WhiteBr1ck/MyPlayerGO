import type { MediaItem } from '../types/app';
import { toPlaylistItem, type PlaylistItem } from './playlist';

/**
 * The folder on screen, in the order it shows: playing one of its files
 * makes it the player's list, files of the same kind only (songs with
 * songs, videos with videos). Anything else gets its list from Go.
 */

const AUDIO = /\.(mp3|flac|m4a|aac|alac|wav|aiff?|ape|ogg|opus|wma|dsf|dff|wv)$/i;
const isAudio = (m: MediaItem) => AUDIO.test(m.path || '');
const same = (a: MediaItem, b: MediaItem) => (a.id && a.id === b.id) || (a.path && a.path === b.path);

let folder: MediaItem[] = [];

export function registerFolderItems(items: MediaItem[]) {
  folder = items;
}

/** The list an item about to play is in, [] when the folder on screen
 * doesn't hold it (the home page, the history). */
export function listFor(item: MediaItem): PlaylistItem[] {
  const audio = isAudio(item);
  const list = folder.filter((m) => m.isRealFile !== false && isAudio(m) === audio && !/\.iso$/i.test(m.path || ''));
  return list.length > 1 && list.some((m) => same(m, item)) ? list.map(toPlaylistItem) : [];
}
