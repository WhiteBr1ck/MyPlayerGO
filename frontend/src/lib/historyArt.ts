import type { HistoryEntry, MountServer } from '../types/app';

/** The media server's item an entry played: recorded, or read from its
 * stream address (entries made before it was recorded). */
export function remoteIdOf(h: HistoryEntry): string {
  if (h.remoteId) return h.remoteId;
  const m = /\/(?:Videos|Audio)\/([0-9a-f-]+)\//i.exec(h.path);
  return m ? m[1] : '';
}

/** The addresses of a media server entry's own artwork, best first: its
 * backdrop, still or poster. Undefined for any other entry. */
export function serverArt(h: HistoryEntry, servers: MountServer[], gatewayBase: string): string[] | undefined {
  const p = servers.find((s) => s.id === h.serverId)?.protocol;
  if (!gatewayBase || (p !== 'Jellyfin' && p !== 'Emby' && p !== 'Plex')) return undefined;
  const id = remoteIdOf(h);
  if (!id) return undefined;
  return ['Backdrop', 'Primary', 'Thumb'].map((t) => `${gatewayBase}/proxy/image/${encodeURIComponent(h.serverId)}/${encodeURIComponent(id)}?type=${t}&w=480`);
}
