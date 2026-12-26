import type { PluginColors, PluginInfo, PluginText, PluginTheme, ResolvedTheme, SoftwareSettings } from '../types/app';
import { mix, rgba } from './color';

/*
 * What the pages make of a plugin's texts and theme colours. (The plugins
 * themselves: lib/plugins.ts; no imports from the app here, so the tests can
 * run it.)
 */

/** A plugin's text in a language: its own, the other Chinese, English, else any (as Go chooses: plugin.Text.In). */
export function pluginText(text: PluginText | undefined, locale: string): string {
  if (!text) return '';
  const other = locale === 'zh-CN' ? 'zh-TW' : locale === 'zh-TW' ? 'zh-CN' : '';
  for (const l of [locale, other, 'en-US', '']) if (text[l]) return text[l];
  for (const l of Object.keys(text).sort()) if (text[l]) return text[l];
  return '';
}

/** The app's own colours a theme's are worked out with (styles/tokens.css). */
const OWN: Record<ResolvedTheme, Required<Omit<PluginColors, 'accent'>>> = {
  light: { window: '#ececee', canvas: '#f8f8f9', raised: '#ffffff', sunken: '#f0f0f2' },
  dark: { window: '#111214', canvas: '#18191c', raised: '#1f2024', sunken: '#141517' },
};

/** The app's own window and canvas, for the swatch of 默认. */
export const ownColors = (mode: ResolvedTheme) => OWN[mode];

/** Every variable a theme may set. */
export const LOOK_VARS = ['--bg-window', '--bg-canvas', '--bg-raised', '--bg-sunken', '--bg-overlay', '--field-bg', '--field-bg-hover', '--field-bg-focus', '--ctl-on-raised'] as const;

/** The variables for a theme's colours: its backgrounds, and what the app draws in between them. */
export function lookVars(c: PluginColors | undefined, mode: ResolvedTheme): Partial<Record<(typeof LOOK_VARS)[number], string>> {
  if (!c) return {};
  const own = OWN[mode];
  const out: ReturnType<typeof lookVars> = {};
  if (c.window) out['--bg-window'] = c.window;
  if (c.canvas) out['--bg-canvas'] = c.canvas;
  if (c.raised) out['--bg-raised'] = c.raised;
  if (c.sunken) out['--bg-sunken'] = c.sunken;
  const canvas = c.canvas || own.canvas;
  const raised = c.raised || own.raised;
  const sunken = c.sunken || own.sunken;
  if (c.canvas || c.raised) out['--bg-overlay'] = rgba(mix(canvas, raised, 0.4), mode === 'dark' ? 0.88 : 0.86);
  // The dark theme's fields are white let through; the light one's are greys of their own.
  if (mode === 'light' && (c.raised || c.sunken)) {
    out['--field-bg'] = mix(sunken, raised, 0.2);
    out['--field-bg-hover'] = mix(sunken, '#000000', 0.008);
    out['--field-bg-focus'] = raised;
    out['--ctl-on-raised'] = mix(sunken, raised, 0.1);
  }
  return out;
}

/** The theme in use: chosen, and its plugin installed and on. */
export function themeInUse(settings: Pick<SoftwareSettings, 'themePack'>, plugins: PluginInfo[]): PluginTheme | undefined {
  if (!settings.themePack) return undefined;
  return plugins.filter((p) => p.enabled && !p.broken).flatMap((p) => p.themes).find((x) => x.id === settings.themePack);
}

/** The accent in use: the theme's, unless the user picked one over it. */
export function accentInUse(settings: Pick<SoftwareSettings, 'themePack' | 'themeAccentOff' | 'accent'>, plugins: PluginInfo[], mode: ResolvedTheme): string {
  const own = settings.accent || 'graphite';
  return (!settings.themeAccentOff && themeInUse(settings, plugins)?.[mode].accent) || own;
}
