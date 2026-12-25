import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { useT } from '../i18n';
import { IconButton } from './ui/Primitives';
import { Glyph } from './icons/Icon';

export const SectionHead: React.FC<{ title: React.ReactNode; meta?: React.ReactNode; action?: React.ReactNode; onMore?: () => void }> = ({ title, meta, action, onMore }) => (
  <div className="mb-3.5 flex items-end justify-between gap-3">
    {onMore ? (
      <button type="button" onClick={onMore} className="section-link group flex min-w-0 items-baseline gap-2.5 text-left">
        <h2 className="t-lg truncate font-semibold">{title}</h2>
        {meta !== undefined && (
          <span className="t-xs t-num shrink-0" style={{ color: 'var(--ink-3)' }}>
            {meta}
          </span>
        )}
        <span className="self-center opacity-50 transition-[opacity,transform] duration-200 group-hover:translate-x-0.5 group-hover:opacity-100" style={{ color: 'var(--ink-2)' }}>
          <Glyph name="chevron-right" size={15} strokeWidth={2.2} />
        </span>
      </button>
    ) : (
      <div className="flex min-w-0 items-baseline gap-2.5">
        <h2 className="t-lg truncate font-semibold">{title}</h2>
        {meta !== undefined && (
          <span className="t-xs t-num shrink-0" style={{ color: 'var(--ink-3)' }}>
            {meta}
          </span>
        )}
      </div>
    )}
    {action}
  </div>
);

/** A horizontal row that scrolls by pages with round arrows on hover. */
/** bleed: the page's side padding, which the row scrolls into. */
export const Shelf: React.FC<{ children: React.ReactNode; gap?: number; bleed?: number }> = ({ children, gap = 16, bleed = 24 }) => {
  const t = useT();
  const ref = useRef<HTMLDivElement | null>(null);
  const [edges, setEdges] = useState({ start: true, end: false });
  // Where the row is: a page opened over it hides it, which takes a row back
  // to its start; it returns here when it is shown again.
  const at = useRef(0);
  const update = () => {
    const el = ref.current;
    if (!el || !el.clientWidth) return;
    at.current = el.scrollLeft;
    const start = el.scrollLeft < 4;
    const end = el.scrollLeft + el.clientWidth >= el.scrollWidth - 4;
    setEdges((e) => (e.start === start && e.end === end ? e : { start, end }));
  };
  // A kept page shown again starts its effects anew.
  useLayoutEffect(() => {
    if (at.current) ref.current?.scrollTo({ left: at.current, behavior: 'instant' });
  }, []);
  useEffect(update, [children]);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    let hidden = false;
    const ro = new ResizeObserver(() => {
      if (!el.clientWidth) {
        hidden = true;
        return;
      }
      if (hidden) el.scrollTo({ left: at.current, behavior: 'instant' });
      hidden = false;
      update();
    });
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  const page = (dir: 1 | -1) => ref.current?.scrollBy({ left: dir * ref.current.clientWidth * 0.86, behavior: 'smooth' });
  return (
    <div className="shelf group relative" style={{ marginLeft: -bleed, marginRight: -bleed }}>
      {/* A scrolling row clips vertically too: the padding (taken back by
          the margin) leaves room for a card lifting on hover and its shadow. */}
      <div
        ref={ref}
        onScroll={update}
        className="shelf-track flex overflow-x-auto"
        style={{ gap, paddingLeft: bleed, paddingRight: bleed, scrollPaddingLeft: bleed, paddingTop: 12, marginTop: -12, paddingBottom: 18, marginBottom: -10 }}
      >
        {children}
      </div>
      {!edges.start && (
        <span className="shelf-arrow left-2">
          <IconButton glyph="chevron-left" label={t('common.prevPage')} size="md" onClick={() => page(-1)} />
        </span>
      )}
      {!edges.end && (
        <span className="shelf-arrow right-2">
          <IconButton glyph="chevron-right" label={t('common.nextPage')} size="md" onClick={() => page(1)} />
        </span>
      )}
    </div>
  );
};

/** Posters laid out downwards: as many a line as fit, a few lines at first,
 * then more at a time. rows: the lines shown at first. */
export const PosterFlow: React.FC<{ count: number; rows?: number; min?: number; children: (i: number) => React.ReactNode }> = ({ count, rows = 3, min = 150, children }) => {
  const t = useT();
  const ref = useRef<HTMLDivElement | null>(null);
  const [cols, setCols] = useState(0);
  const [lines, setLines] = useState(rows);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const measure = () => {
      if (el.clientWidth) setCols(Math.max(1, Math.floor((el.clientWidth + 16) / (min + 16))));
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  }, [min]);
  const shown = Math.min(count, cols * lines);
  const left = count - shown;
  return (
    <div>
      <div ref={ref} className="card-grid grid gap-x-4 gap-y-6" style={{ gridTemplateColumns: `repeat(${cols || 'auto-fill'}, minmax(${cols ? 0 : `${min}px`}, 1fr))` }}>
        {Array.from({ length: cols ? shown : 0 }, (_, i) => children(i))}
      </div>
      {cols > 0 && (left > 0 || lines > rows) && (
        <div className="mt-5 flex justify-center gap-2">
          {left > 0 && (
            <button type="button" className="btn" data-size="sm" onClick={() => setLines((n) => n + 8)}>
              {t('home.showMore', { count: left })}
              <Glyph name="chevron-down" size={12} />
            </button>
          )}
          {lines > rows && (
            <button
              type="button"
              className="btn"
              data-size="sm"
              onClick={() => {
                setLines(rows);
                ref.current?.closest('section')?.scrollIntoView({ block: 'nearest' });
              }}
            >
              {t('home.showLess')}
            </button>
          )}
        </div>
      )}
    </div>
  );
};
