import React, { useRef } from 'react';
import { useApp } from '../context/AppStore';
import { useT } from '../i18n';
import { sidebarEntries } from '../lib/sidebarEntries';
import type { SidebarEntry } from '../types/app';
import { Glyph, Icon } from './icons/Icon';
import { useSidebarReorder } from './sidebarReorder';
import { Button, SettingGroup, Switch } from './ui/Primitives';

/** 侧栏: which entries it shows, and in which order (dragged, or the arrow keys on the grip). */
export const SidebarSettings: React.FC = () => {
  const t = useT();
  const { settings, updateSettings } = useApp();
  const root = useRef<HTMLDivElement | null>(null);
  const list = sidebarEntries(settings.sidebarMain);
  const ids = list.map((e) => e.id);
  const hidden = settings.sidebarHide ?? [];
  const reorder = useSidebarReorder(root, (_, keys) => updateSettings({ sidebarMain: keys as SidebarEntry[] }));
  const move = (id: SidebarEntry, by: number) => {
    const i = ids.indexOf(id);
    if (i + by < 0 || i + by >= ids.length) return;
    const next = ids.filter((x) => x !== id);
    next.splice(i + by, 0, id);
    updateSettings({ sidebarMain: next });
  };
  const changed = Boolean(settings.sidebarMain?.length || hidden.length);
  return (
    <SettingGroup
      title={t('settings.home.groupSidebar')}
      action={
        changed ? (
          <Button size="sm" onClick={() => updateSettings({ sidebarMain: [], sidebarHide: [] })}>
            {t('settings.home.sidebarReset')}
          </Button>
        ) : undefined
      }
    >
      <div ref={root} className="relative p-1.5">
        {list.map((e) => {
          const label = t(e.labelKey);
          const on = !hidden.includes(e.id);
          return (
            <div key={e.id} {...reorder('settings', e.id)} data-setting={label} data-setting-icon={e.icon} className="side-row flex h-12 items-center gap-3 rounded-[11px] px-2.5">
              <button
                type="button"
                className="side-grip flex h-7 w-6 shrink-0 items-center justify-center rounded-[7px]"
                aria-label={t('settings.home.moveEntry', { name: label })}
                onKeyDown={(k) => {
                  if (k.key !== 'ArrowUp' && k.key !== 'ArrowDown') return;
                  k.preventDefault();
                  move(e.id, k.key === 'ArrowUp' ? -1 : 1);
                }}
              >
                <Glyph name="grip" size={14} />
              </button>
              <span className="flex shrink-0" style={{ color: 'var(--ink-2)', opacity: on ? 1 : 0.45, transition: 'opacity var(--dur-2) var(--ease-out)' }}>
                <Icon name={e.icon} size={18} still />
              </span>
              <span className="t-base min-w-0 flex-1 truncate font-medium" style={{ color: on ? 'var(--ink-1)' : 'var(--ink-3)', transition: 'color var(--dur-2) var(--ease-out)' }}>
                {label}
              </span>
              {e.id !== 'home' && <Switch checked={on} onChange={(v) => updateSettings({ sidebarHide: v ? hidden.filter((x) => x !== e.id) : [...hidden, e.id] })} ariaLabel={label} />}
            </div>
          );
        })}
      </div>
    </SettingGroup>
  );
};
