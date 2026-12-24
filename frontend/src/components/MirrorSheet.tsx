import React, { useEffect, useState } from 'react';
import { Button, TextField } from './ui/Primitives';
import { Sheet } from './ui/Overlay';
import { useApp } from '../context/AppStore';
import { desktopBridge, errorMessage, type MetaMirrors } from '../lib/bridge';
import { resetMetaMisses } from '../lib/meta';
import { useT } from '../i18n';

const FIELDS = [
  { id: 'tmdbApi', labelKey: 'settings.mirrors.tmdbApi', own: 'https://api.themoviedb.org/3' },
  { id: 'tmdbImage', labelKey: 'settings.mirrors.tmdbImage', own: 'https://image.tmdb.org/t/p' },
  { id: 'bangumiApi', labelKey: 'settings.mirrors.bangumiApi', own: 'https://api.bgm.tv' },
  { id: 'bangumiImage', labelKey: 'settings.mirrors.bangumiImage', own: 'https://lain.bgm.tv' },
] as const;

/** 自定义数据源: other addresses for TMDB and Bangumi, checked before they
 * are kept. */
export const MirrorSheet: React.FC<{ open: boolean; onClose: () => void }> = ({ open, onClose }) => {
  const tr = useT();
  const { settings, updateSettings, isDesktop, showToast } = useApp();
  const [v, setV] = useState<MetaMirrors>({ tmdbApi: '', tmdbImage: '', bangumiApi: '', bangumiImage: '' });
  const [errs, setErrs] = useState<Partial<MetaMirrors>>({});
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    if (!open) return;
    setErrs({});
    setV({ tmdbApi: settings.tmdbApiUrl ?? '', tmdbImage: settings.tmdbImageUrl ?? '', bangumiApi: settings.bangumiApiUrl ?? '', bangumiImage: settings.bangumiImageUrl ?? '' });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);
  const save = async () => {
    setBusy(true);
    try {
      const bad = isDesktop ? await desktopBridge.metaSetMirrors(v) : {};
      setErrs(bad);
      if (Object.keys(bad).length) return;
      const st = isDesktop ? (await desktopBridge.getState()).settings : undefined;
      updateSettings({ tmdbApiUrl: st?.tmdbApiUrl ?? '', tmdbImageUrl: st?.tmdbImageUrl ?? '', bangumiApiUrl: st?.bangumiApiUrl ?? '', bangumiImageUrl: st?.bangumiImageUrl ?? '' });
      resetMetaMisses();
      showToast(tr('settings.mirrors.saved'));
      onClose();
    } catch (e) {
      showToast(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };
  return (
    <Sheet
      open={open}
      onClose={() => !busy && onClose()}
      width={520}
      title={tr('settings.mirrors.title')}
      subtitle={tr('settings.mirrors.subtitle')}
      footer={
        <>
          <span className="flex-1" />
          <Button onClick={onClose} disabled={busy}>
            {tr('common.cancel')}
          </Button>
          <Button variant="primary" loading={busy} onClick={() => void save()}>
            {tr('settings.mirrors.save')}
          </Button>
        </>
      }
    >
      <div className="space-y-4">
        {FIELDS.map((f) => (
          <TextField
            key={f.id}
            label={tr(f.labelKey)}
            mono
            value={v[f.id]}
            placeholder={f.own}
            invalid={Boolean(errs[f.id])}
            hint={errs[f.id] || (f.id === 'tmdbApi' ? tr('settings.mirrors.keyHint') : undefined)}
            spellCheck={false}
            onChange={(e) => {
              setV({ ...v, [f.id]: e.target.value });
              if (errs[f.id]) setErrs({ ...errs, [f.id]: undefined });
            }}
          />
        ))}
      </div>
    </Sheet>
  );
};
