import React, { useRef, useState } from 'react';
import { useApp } from '../context/AppStore';
import { extLabel, useLocale, useT } from '../i18n';
import { desktopBridge, errorMessage } from '../lib/bridge';
import { pluginText } from '../lib/pluginLook';
import { setPlugins, usePlugins } from '../lib/plugins';
import { vLabel } from '../lib/appUpdate';
import type { PluginInfo, PluginOffer } from '../types/app';
import { Icon, type IconName } from './icons/Icon';
import { LookSwatch } from './ThemePicker';
import { Sheet } from './ui/Overlay';
import { Button, IconButton, SettingGroup, SettingRow, Switch } from './ui/Primitives';

/*
 * 插件 on Settings › 扩展插件: the installed third-party plugins, 从文件安装
 * and its sheet. (What they bring shows elsewhere: shaders in the player's
 * 画质增强, HDR presets in 画面与 HDR, themes in 外观.)
 */

const plIcon = (p: PluginInfo): IconName => (p.shaders.length ? 'wand' : p.hdrPresets.length ? 'sun' : p.themes.length ? 'palette' : 'circle-alert');

const Chip: React.FC<{ icon: IconName; size?: number }> = ({ icon, size = 36 }) => (
  <span className="flex shrink-0 items-center justify-center rounded-full" style={{ width: size, height: size, background: 'var(--accent-soft)', color: 'var(--accent-ink)' }} data-kubai-trigger>
    <Icon name={icon} size={size > 36 ? 20 : 17} />
  </span>
);

/** "1 个着色器，2 个主题" */
function useCounts() {
  const tr = useT();
  return (p: PluginInfo) =>
    [
      p.shaders.length ? tr('settings.plugins.nShaders', { count: p.shaders.length }) : '',
      p.hdrPresets.length ? tr('settings.plugins.nPresets', { count: p.hdrPresets.length }) : '',
      p.themes.length ? tr('settings.plugins.nThemes', { count: p.themes.length }) : '',
    ]
      .filter(Boolean)
      .join(tr('common.commaSep'));
}

/** What a plugin says about itself and what is in it. */
const PluginFacts: React.FC<{ plugin: PluginInfo }> = ({ plugin: p }) => {
  const tr = useT();
  const locale = useLocale();
  const { showToast } = useApp();
  const facts: [string, React.ReactNode][] = [
    [tr('settings.plugins.author'), p.author || tr('settings.plugins.unnamed')],
    [tr('settings.plugins.license'), p.license || tr('settings.plugins.unnamed')],
  ];
  if (p.homepage)
    facts.push([
      tr('settings.plugins.homepage'),
      <button
        key="home"
        type="button"
        className="ease-ui inline-flex max-w-full items-center gap-1 hover:underline"
        style={{ color: 'var(--accent-ink)' }}
        onClick={() => void desktopBridge.openExternal(p.homepage).catch((e) => showToast(errorMessage(e)))}
      >
        <span className="truncate">{p.homepage.replace(/^https:\/\//, '')}</span>
        <Icon name="external-link" size={12} />
      </button>,
    ]);
  const parts: { icon: IconName; title: string; items: { key: string; name: string; note?: string; art?: React.ReactNode }[] }[] = [
    { icon: 'wand', title: tr('settings.plugins.nShaders', { count: p.shaders.length }), items: p.shaders.map((s) => ({ key: s.id, name: pluginText(s.name, locale), note: pluginText(s.description, locale) })) },
    { icon: 'sun', title: tr('settings.plugins.nPresets', { count: p.hdrPresets.length }), items: p.hdrPresets.map((s) => ({ key: s.id, name: pluginText(s.name, locale) })) },
    {
      icon: 'palette',
      title: tr('settings.plugins.nThemes', { count: p.themes.length }),
      items: p.themes.map((s) => ({
        key: s.id,
        name: pluginText(s.name, locale),
        art: (
          <span className="flex gap-1">
            {(['light', 'dark'] as const).map((m) => Object.keys(s[m]).length > 0 && <LookSwatch key={m} mode={m} colors={s[m]} />)}
          </span>
        ),
      })),
    },
  ];
  return (
    <div className="space-y-4">
      {pluginText(p.description, locale) && (
        <div className="t-base" style={{ color: 'var(--ink-2)' }}>
          {pluginText(p.description, locale)}
        </div>
      )}
      <div className="hairline overflow-hidden rounded-[14px]">
        {parts
          .filter((x) => x.items.length > 0)
          .map((x, i, all) => (
            <div key={x.icon} className={`flex gap-3 px-4 py-3 ${i === all.length - 1 ? '' : 'hairline-b'}`}>
              <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full" style={{ background: 'var(--ctl-base)', color: 'var(--ink-2)' }}>
                <Icon name={x.icon} size={16} still />
              </span>
              <div className="min-w-0 flex-1 space-y-1.5">
                <div className="t-xs pt-2" style={{ color: 'var(--ink-3)' }}>
                  {x.title}
                </div>
                {x.items.map((it) => (
                  <div key={it.key} className="flex items-center gap-2">
                    <div className="min-w-0 flex-1">
                      <div className="t-base truncate font-medium">{it.name}</div>
                      {it.note && (
                        <div className="t-xs" style={{ color: 'var(--ink-3)' }}>
                          {it.note}
                        </div>
                      )}
                    </div>
                    {it.art}
                  </div>
                ))}
              </div>
            </div>
          ))}
      </div>
      <div className="grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 gap-y-1.5 px-1">
        {facts.map(([k, v]) => (
          <React.Fragment key={k}>
            <span className="t-xs" style={{ color: 'var(--ink-3)' }}>
              {k}
            </span>
            <span className="t-xs min-w-0 truncate">{v}</span>
          </React.Fragment>
        ))}
      </div>
      <div className="t-xs px-1" style={{ color: 'var(--ink-3)' }}>
        {tr('settings.plugins.thirdParty')}
      </div>
    </div>
  );
};

/** 从文件安装: one of the app's extensions, fetched some other way, or a plugin (shown first, installed on a yes). */
export const InstallFileRow: React.FC<{ last?: boolean }> = ({ last }) => {
  const tr = useT();
  const locale = useLocale();
  const { isDesktop, extensions, showToast } = useApp();
  const [busy, setBusy] = useState(false);
  const [offer, setOffer] = useState<PluginOffer | null>(null);
  const [refused, setRefused] = useState('');
  const [installing, setInstalling] = useState(false);
  const pick = async () => {
    if (!isDesktop) return;
    setBusy(true);
    try {
      const r = await desktopBridge.pluginPickFile();
      if (r.extension) showToast(tr('toast.extInstalled', { name: extLabel(r.extension, extensions.find((e) => e.id === r.extension)?.name ?? r.extension) }));
      setRefused(r.refused);
      setOffer(r.offer);
    } catch (e) {
      showToast(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };
  const no = () => {
    if (installing) return;
    if (offer) void desktopBridge.pluginDrop(offer.token).catch(() => {});
    setOffer(null);
  };
  const yes = async () => {
    if (!offer) return;
    setInstalling(true);
    try {
      setPlugins(await desktopBridge.pluginInstall(offer.token));
      // Where to find what it brought: nothing changes by itself. After an update the user knows.
      const { shaders, hdrPresets, name } = offer.plugin;
      const where = offer.replaces ? 'toast.extInstalled' : shaders.length ? 'settings.plugins.gotShader' : hdrPresets.length ? 'settings.plugins.gotPreset' : 'settings.plugins.gotTheme';
      showToast(tr(where, { name: pluginText(name, locale) }));
    } catch (e) {
      setRefused(errorMessage(e));
    } finally {
      setInstalling(false);
      setOffer(null);
    }
  };
  const p = offer?.plugin;
  const from = offer?.replaces === '?' ? '' : (offer?.replaces ?? '');
  return (
    <>
      <SettingRow
        icon="folder-open"
        label={tr('settings.lab.installFileLabel')}
        description={tr('settings.lab.installFileDesc')}
        last={last}
        control={
          <Button size="sm" loading={busy} onClick={() => void pick()}>
            {tr('settings.lab.installFilePick')}
          </Button>
        }
      />
      <Sheet
        open={offer !== null}
        onClose={no}
        width={480}
        leading={p && <Chip icon={plIcon(p)} size={40} />}
        title={p && pluginText(p.name, locale)}
        subtitle={p && (from && from !== p.version ? `${vLabel(from)} → ${vLabel(p.version)}` : vLabel(p.version))}
        footer={
          <>
            <span className="flex-1" />
            <Button onClick={no}>{tr('common.cancel')}</Button>
            <Button variant="primary" loading={installing} onClick={() => void yes()} data-autofocus>
              {tr(!offer?.replaces ? 'settings.plugins.install' : from === p?.version ? 'settings.plugins.reinstall' : 'settings.lab.update')}
            </Button>
          </>
        }
      >
        {p && <PluginFacts plugin={p} />}
      </Sheet>
      <Sheet
        open={refused !== ''}
        onClose={() => setRefused('')}
        width={440}
        title={tr('settings.plugins.refused')}
        footer={
          <>
            <span className="flex-1" />
            <Button variant="primary" onClick={() => setRefused('')} data-autofocus>
              {tr('common.close')}
            </Button>
          </>
        }
      >
        <div className="t-base break-words select-text" style={{ color: 'var(--ink-2)' }}>
          {refused}
        </div>
      </Sheet>
    </>
  );
};

/** 插件: the installed ones, each with its switch and its details. */
export const PluginGroup: React.FC<{ picture?: boolean }> = ({ picture = false }) => {
  const tr = useT();
  const locale = useLocale();
  const { showToast } = useApp();
  const counts = useCounts();
  const all = usePlugins() ?? [];
  const list = picture ? all.filter((p) => p.shaders.length + p.hdrPresets.length > 0) : all;
  // The sheets keep what they showed while they close.
  const [details, setDetails] = useState<string | null>(null);
  const [removing, setRemoving] = useState<string | null>(null);
  const shown = useRef<PluginInfo | undefined>(undefined);
  const id = details ?? removing;
  if (id) shown.current = all.find((p) => p.id === id) ?? shown.current;
  const cur = shown.current;
  const name = (p: PluginInfo) => pluginText(p.name, locale);
  const run = (f: Promise<PluginInfo[]>) => void f.then(setPlugins).catch((e) => showToast(errorMessage(e)));
  return (
    <>
      {list.length > 0 && (
        <SettingGroup title={tr('settings.plugins.group')}>
          {list.map((p, i) => (
            <div key={p.id} className={`flex min-h-[60px] items-center gap-3 px-4 py-3 ${i === list.length - 1 ? '' : 'hairline-b'}`} data-setting={name(p)} data-setting-desc={pluginText(p.description, locale) || undefined} data-setting-icon={plIcon(p)}>
              <Chip icon={plIcon(p)} />
              <div className="min-w-0 flex-1">
                <div className="t-base truncate font-medium">{name(p)}</div>
                <div className="t-xs truncate" style={{ color: p.broken ? 'var(--warn)' : 'var(--ink-3)' }}>
                  {p.broken ? tr('settings.plugins.broken') : counts(p)}
                </div>
              </div>
              <div className="flex shrink-0 items-center gap-2">
                {p.version && (
                  <span className="t-xs t-num mr-1 whitespace-nowrap" style={{ color: 'var(--ink-3)' }}>
                    {vLabel(p.version)}
                  </span>
                )}
                <IconButton icon="info" label={tr('settings.plugins.details')} size="sm" onClick={() => setDetails(p.id)} />
                <div className="flex w-8 justify-end">
                  {!p.broken && <Switch size="sm" checked={p.enabled} onChange={(on) => run(desktopBridge.pluginSetEnabled(p.id, on))} ariaLabel={tr('settings.lab.toggleExtAria', { name: name(p) })} />}
                </div>
              </div>
            </div>
          ))}
        </SettingGroup>
      )}
      <Sheet
        open={details !== null}
        onClose={() => setDetails(null)}
        width={480}
        leading={cur && <Chip icon={plIcon(cur)} size={40} />}
        title={cur && name(cur)}
        subtitle={cur?.version ? vLabel(cur.version) : undefined}
        footer={
          <>
            <Button
              variant="danger"
              onClick={() => {
                setRemoving(details);
                setDetails(null);
              }}
            >
              {tr('common.uninstall')}
            </Button>
            <span className="flex-1" />
            <Button variant="primary" onClick={() => setDetails(null)}>
              {tr('common.done')}
            </Button>
          </>
        }
      >
        {cur?.broken ? (
          <div className="t-base break-words" style={{ color: 'var(--ink-2)' }}>
            {tr('settings.plugins.brokenBody', { reason: cur.broken })}
          </div>
        ) : (
          cur && <PluginFacts plugin={cur} />
        )}
      </Sheet>
      <Sheet
        open={removing !== null}
        onClose={() => setRemoving(null)}
        width={440}
        title={cur && tr('settings.lab.uninstallTitle', { name: name(cur) })}
        footer={
          <>
            <span className="flex-1" />
            <Button onClick={() => setRemoving(null)}>{tr('common.cancel')}</Button>
            <Button
              variant="danger"
              onClick={() => {
                if (removing) run(desktopBridge.pluginUninstall(removing));
                setRemoving(null);
              }}
            >
              {tr('common.uninstall')}
            </Button>
          </>
        }
      >
        <div className="t-base" style={{ color: 'var(--ink-2)' }}>
          {tr('settings.plugins.uninstallBody')}
        </div>
      </Sheet>
    </>
  );
};
