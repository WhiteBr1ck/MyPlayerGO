import type { IconName } from '../components/icons/Icon';
import type { MessageKey } from '../i18n';
import type { LocalLibraryType } from '../types/app';

export const LIBRARY_TYPE_META: { id: LocalLibraryType; icon: IconName; labelKey: MessageKey; descKey: MessageKey }[] = [
  { id: 'movie', icon: 'film', labelKey: 'localLib.types.movie', descKey: 'localLib.types.movieDesc' },
  { id: 'tv', icon: 'tv', labelKey: 'localLib.types.tv', descKey: 'localLib.types.tvDesc' },
  { id: 'anime', icon: 'sparkles', labelKey: 'localLib.types.anime', descKey: 'localLib.types.animeDesc' },
  { id: 'vr', icon: 'eye', labelKey: 'localLib.types.vr', descKey: 'localLib.types.vrDesc' },
  { id: 'mixed', icon: 'library', labelKey: 'localLib.types.mixed', descKey: 'localLib.types.mixedDesc' },
];

export function libraryTypeIcon(type: LocalLibraryType): IconName {
  return LIBRARY_TYPE_META.find((x) => x.id === type)?.icon ?? 'library';
}
