import React, { useEffect, useState } from 'react';
import { useApp } from '../context/AppStore';
import { useT } from '../i18n';
import { onForget } from '../lib/pages';
import { desktopBridge, errorMessage, type Still, type StillsRequest } from '../lib/bridge';
import { SectionHead, Shelf } from './Shelf';

/** What was found, for coming back to a page. */
const found = new Map<string, Still[]>();
onForget(() => found.clear());

/**
 * 剧照: a row of pictures of the film on its page, from its folder, the
 * media server or TMDB; one opens in the player, with the others before and
 * after it. Nothing is there when there are none.
 */
export const Stills: React.FC<{ of: StillsRequest | null; bleed: number }> = ({ of, bleed }) => {
  const t = useT();
  const { isDesktop, showToast, settings } = useApp();
  const key = of ? JSON.stringify(of) : '';
  const [list, setList] = useState<Still[]>(() => found.get(key) ?? []);
  const [bad, setBad] = useState<ReadonlySet<string>>(new Set());
  useEffect(() => {
    setList(found.get(key) ?? []);
    if (!isDesktop || !key) return;
    let live = true;
    void desktopBridge
      .stills(JSON.parse(key) as StillsRequest)
      .then((l) => {
        found.set(key, l);
        if (live) setList(l);
      })
      .catch(() => {});
    return () => {
      live = false;
    };
  }, [isDesktop, key]);
  const shown = list.filter((s) => !bad.has(s.path));
  if (!shown.length) return null;
  const open = (s: Still) =>
    void desktopBridge
      .playMediaFrom(
        { path: s.path, title: s.title, serverId: s.serverId, mediaId: `still:${s.path}`, startSec: 0, hasBlurayMenu: false, standalone: false, newWindow: Boolean(settings.multiInstance) },
        shown.map((x) => ({ title: x.title, playTitle: x.title, thumbUrl: x.thumbUrl, path: x.path, serverId: x.serverId, mediaId: `still:${x.path}` })),
      )
      .catch((e) => showToast(errorMessage(e)));
  return (
    <section className="anim-fade">
      <SectionHead title={t('detail.stills')} meta={shown.length} />
      <Shelf gap={14} bleed={bleed}>
        {shown.map((s, i) => (
          <button key={s.path} type="button" aria-label={s.title} onClick={() => open(s)} className="media-card anim-item w-[264px] shrink-0" style={{ '--i': Math.min(i, 10) } as React.CSSProperties}>
            <span className="media-frame relative block aspect-video w-full overflow-hidden">
              <img src={s.thumbUrl} alt="" loading="lazy" decoding="async" draggable={false} onError={() => setBad((b) => new Set(b).add(s.path))} className="media-art h-full w-full object-cover" />
            </span>
          </button>
        ))}
      </Shelf>
    </section>
  );
};
