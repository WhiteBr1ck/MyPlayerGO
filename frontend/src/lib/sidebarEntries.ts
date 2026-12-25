import type { MessageKey } from '../i18n';
import type { IconName } from '../components/icons/Icon';
import type { SidebarEntry } from '../types/app';

/** The sidebar's own entries, in the order they have at first. 首页 can't be hidden. */
export const SIDEBAR_ENTRIES: { id: SidebarEntry; labelKey: MessageKey; icon: IconName }[] = [
  { id: 'home', labelKey: 'nav.home', icon: 'home' },
  { id: 'servers', labelKey: 'nav.servers', icon: 'server-rack' },
  { id: 'history', labelKey: 'nav.history', icon: 'history' },
  { id: 'favorites', labelKey: 'nav.favorites', icon: 'heart' },
  { id: 'downloads', labelKey: 'nav.downloads', icon: 'download' },
  { id: 'iptv', labelKey: 'iptv.nav', icon: 'tv' },
];

/** All entries in the user's order; one it doesn't name (added by an update) comes after those. */
export function sidebarEntries(order: SidebarEntry[] = []) {
  const at = (id: SidebarEntry) => (order.includes(id) ? order.indexOf(id) : order.length);
  return SIDEBAR_ENTRIES.slice().sort((a, b) => at(a.id) - at(b.id));
}

/** The whole order after the shown entries were put as `shown`: hidden ones keep their places. */
export function withShown(all: SidebarEntry[], shown: SidebarEntry[]): SidebarEntry[] {
  const next = shown.slice();
  return all.map((id) => (shown.includes(id) ? next.shift()! : id));
}
