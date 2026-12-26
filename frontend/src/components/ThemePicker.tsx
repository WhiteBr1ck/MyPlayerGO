import React, { useRef } from 'react';
import { useApp } from '../context/AppStore';
import { useLocale, useT } from '../i18n';
import { resolveAccent } from '../lib/accent';
import { ownColors, pluginText, themeInUse } from '../lib/pluginLook';
import { usePlugins } from '../lib/plugins';
import type { PluginColors, ResolvedTheme } from '../types/app';
import { Icon } from './icons/Icon';
import { GlidePill, useGlideActive } from './ui/Glide';

/** A theme in small: its window, a page on it and the accent. */
export const LookSwatch: React.FC<{ colors: PluginColors; mode: ResolvedTheme }> = ({ colors, mode }) => {
  const own = ownColors(mode);
  return (
    <span aria-hidden className="relative block h-[18px] w-[28px] shrink-0 overflow-hidden rounded-[5px]" style={{ background: colors.window || own.window, boxShadow: 'inset 0 0 0 0.5px rgba(128,128,128,0.45)' }}>
      <span className="absolute top-[3px] right-0 bottom-0 left-[8px] rounded-tl-[3px]" style={{ background: colors.canvas || own.canvas }} />
      <span className="absolute top-[7px] left-[14px] h-[7px] w-[7px] rounded-full" style={{ background: colors.accent || resolveAccent('graphite', mode) }} />
    </span>
  );
};

/** 主题配色: the app's own colours or a plugin's (shown only when a plugin that is on brings one). */
export const ThemePicker: React.FC = () => {
  const tr = useT();
  const locale = useLocale();
  const { settings, updateSettings, resolvedTheme } = useApp();
  const plugins = usePlugins() ?? [];
  const themes = plugins.filter((p) => p.enabled && !p.broken).flatMap((p) => p.themes);
  const cur = themeInUse(settings, plugins)?.id ?? '';
  const ref = useRef<HTMLDivElement | null>(null);
  const glide = useGlideActive(ref, cur || 'own', [themes.length, locale]);
  if (themes.length === 0) return null;
  const items = [{ id: '', name: tr('settings.appearance.lookOwn'), colors: { accent: resolveAccent(settings.accent, resolvedTheme) } as PluginColors, tip: '' }].concat(
    themes.map((x) => ({
      id: x.id,
      name: pluginText(x.name, locale),
      colors: x[resolvedTheme],
      // A theme for the other appearance only changes nothing now.
      tip: Object.keys(x[resolvedTheme]).length > 0 ? '' : tr(resolvedTheme === 'dark' ? 'settings.appearance.lookLightOnly' : 'settings.appearance.lookDarkOnly'),
    })),
  );
  return (
    <div className="flex min-h-[56px] items-center justify-between gap-4 px-4 py-3" data-setting={tr('settings.appearance.lookLabel')} data-setting-icon="palette">
      <span className="flex shrink-0 items-center gap-3">
        <span className="flex h-8 w-8 items-center justify-center rounded-full" style={{ background: 'var(--ctl-base)', color: 'var(--ink-2)' }}>
          <Icon name="palette" size={16} still />
        </span>
        <span className="t-base font-medium">{tr('settings.appearance.lookLabel')}</span>
      </span>
      <div ref={ref} role="radiogroup" aria-label={tr('settings.appearance.lookLabel')} className="relative flex flex-wrap justify-end gap-1">
        <GlidePill {...glide} className="rounded-full" style={{ background: 'var(--accent-soft-strong)', borderRadius: 9999 }} />
        {items.map((x) => (
          <button
            key={x.id}
            type="button"
            role="radio"
            aria-checked={x.id === cur}
            data-glide={x.id || 'own'}
            data-tip={x.tip || undefined}
            onClick={() => updateSettings({ themePack: x.id, themeAccentOff: false })}
            className="relative z-[1] flex h-8 max-w-[180px] items-center gap-2 rounded-full pr-3 pl-2"
            style={{ color: x.id === cur ? 'var(--accent-ink)' : 'var(--ink-2)', transition: 'color var(--dur-2) var(--ease-out)' }}
          >
            <LookSwatch colors={x.colors} mode={resolvedTheme} />
            <span className="t-xs truncate font-medium">{x.name}</span>
          </button>
        ))}
      </div>
    </div>
  );
};
