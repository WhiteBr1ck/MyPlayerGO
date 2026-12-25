import type { MediaItem } from '../types/app';
import { toPlaylistItem, type PlaylistItem } from './playlist';

/**
 * The folder on screen, in the order it shows: playing one of its files
 * makes it the player's list, files of the same kind only (songs with
 * songs, videos with videos, pictures with pictures). Anything else gets its list from Go.
 */

const AUDIO = /\.(mp3|flac|m4a|aac|alac|wav|aiff?|ape|ogg|opus|wma|dsf|dff|wv)$/i;
const isAudio = (m: MediaItem) => AUDIO.test(m.path || '');

/** What a file is, for the folder's filter and the player's list. */
export type MediaClass = 'video' | 'image' | 'audio';
export const mediaClass = (m: MediaItem): MediaClass => (m.kind === 'image' ? 'image' : m.kind === 'music' || isAudio(m) ? 'audio' : 'video');
const same = (a: MediaItem, b: MediaItem) => (a.id && a.id === b.id) || (a.path && a.path === b.path);

let folder: MediaItem[] = [];

export function registerFolderItems(items: MediaItem[]) {
  folder = items;
}

/** The list an item about to play is in, [] when the folder on screen
 * doesn't hold it (the home page, the history). */
export function listFor(item: MediaItem): PlaylistItem[] {
  const kind = mediaClass(item);
  const list = folder.filter((m) => m.isRealFile !== false && mediaClass(m) === kind && !/\.iso$/i.test(m.path || ''));
  return list.length > 1 && list.some((m) => same(m, item)) ? list.map(toPlaylistItem) : [];
}
