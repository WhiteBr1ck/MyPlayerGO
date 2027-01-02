import React, { useEffect, useMemo, useState } from 'react';
import { useApp } from '../context/AppStore';
import { useT } from '../i18n';
import { desktopBridge, errorMessage } from '../lib/bridge';
import { metaKey, useMetaList } from '../lib/meta';
import { registerFolderItems } from '../lib/queue';
import { LocalSeriesPage, type LocalSeriesGroup } from './LocalSeries';
import { Button, EmptyState, IconButton } from './ui/Primitives';
import type { LocalLibraryCard, LocalLibraryShowDetail, MetaView } from '../types/app';

export const LocalLibraryShowPage: React.FC<{ libraryId: string; card: LocalLibraryCard; onBack: () => void }> = ({ libraryId, card, onBack }) => {
  const tr = useT();
  const { isDesktop } = useApp();
  const [detail, setDetail] = useState<LocalLibraryShowDetail | null>(null);
  const [error, setError] = useState('');
  const [retry, setRetry] = useState(0);

  useEffect(() => {
    if (!isDesktop) {
      if (card.sample) {
        setDetail({
          key: card.key,
          title: card.title,
          posterUrl: card.posterUrl,
          backdropUrl: card.backdropUrl,
          episodes: [{ item: card.sample, season: 1, episode: 1 }],
        });
      }
      return;
    }
    let alive = true;
    setError('');
    desktopBridge
      .localLibraryShow(libraryId, card.key)
      .then((res) => alive && setDetail(res))
      .catch((e) => alive && setError(errorMessage(e)));
    return () => {
      alive = false;
    };
  }, [isDesktop, libraryId, card, retry]);

  const items = useMemo(() => (detail?.episodes ?? []).map((e) => e.item), [detail]);
  useEffect(() => {
    if (items.length) registerFolderItems(items);
  }, [items]);

  const metas = useMetaList(items);
  const sig = metas.map((m) => (m ? `${m.source}${m.id}${m.season ?? ''}x${m.episode ?? ''}${m.title}` : '')).join(',');

  const group = useMemo<LocalSeriesGroup | null>(() => {
    if (!detail || (!detail.episodes?.length && !detail.extras?.length)) return null;
    const found = metas.find((m) => m?.kind === 'tv' && m.posterUrl) ?? metas.find((m) => m?.kind === 'tv');
    const bare: MetaView = {
      key: '',
      source: '',
      id: 0,
      kind: 'tv',
      title: detail.title || card.title,
      originalTitle: card.originalTitle ?? '',
      year: card.year ?? 0,
      overview: '',
      tagline: '',
      genres: card.genres ?? [],
      rating: card.rating ?? 0,
      runtimeMin: 0,
      cast: [],
      locked: false,
    };
    const show: MetaView = {
      ...(found ?? bare),
      posterUrl: detail.posterUrl || card.posterUrl || found?.posterUrl,
      backdropUrl: detail.backdropUrl || card.backdropUrl || found?.backdropUrl,
    };
    const conflicts = new Set<string>();
    const episodes = (detail.episodes ?? []).map((e, i) => {
      if (e.conflict) conflicts.add(e.item.path);
      const m = metas[i];
      const base = m?.kind === 'tv' ? m : { ...bare, title: show.title, backdropUrl: show.backdropUrl, key: metaKey(e.item) };
      // Preserve authoritative Season (including 0 for Specials) from backend BuildShowDetail.
      return {
        item: e.item,
        meta: { ...base, season: e.season, episode: e.episode > 0 ? e.episode : m?.episode ?? 0 },
      };
    });
    const extras = (detail.extras ?? []).map((e) => ({
      item: e.item,
      meta: { ...bare, title: show.title, backdropUrl: show.backdropUrl, key: metaKey(e.item), season: 0, episode: 0 },
    }));
    return {
      key: `locallib|${libraryId}|${detail.key}`,
      meta: show,
      episodes,
      extras,
      conflicts: conflicts.size > 0 ? conflicts : undefined,
      conflictCount: detail.conflictCount,
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [detail, sig, card, libraryId]);

  if (group) return <LocalSeriesPage group={group} onBack={onBack} />;
  return (
    <div className="px-6 pt-2">
      <IconButton glyph="arrow-left" label={tr('common.back')} size="sm" onClick={onBack} />
      {error ? (
        <EmptyState icon="circle-alert" title={tr('browser.openError')} description={error}>
          <Button variant="primary" icon="rotate-cw" onClick={() => setRetry((n) => n + 1)}>
            {tr('common.retry')}
          </Button>
        </EmptyState>
      ) : (
        <div className="flex min-h-[320px] items-center justify-center" style={{ color: 'var(--ink-3)' }}>
          <span className="spinner anim-fade" style={{ width: 22, height: 22 }} />
        </div>
      )}
    </div>
  );
};

export default LocalLibraryShowPage;
