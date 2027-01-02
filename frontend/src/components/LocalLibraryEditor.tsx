import React, { useEffect, useState } from 'react';
import { useApp } from '../context/AppStore';
import { useT, type MessageKey } from '../i18n';
import { desktopBridge, errorMessage } from '../lib/bridge';
import { Sheet } from './ui/Overlay';
import { Button, IconButton, Segmented, Switch, TextField } from './ui/Primitives';
import { Glyph, Icon } from './icons/Icon';
import { LIBRARY_TYPE_META, libraryTypeIcon } from '../lib/libraryIcons';
import type {
  LocalLibrary,
  LocalLibraryMediaInfoMode,
  LocalLibraryRescan,
  LocalLibrarySaveNfo,
  LocalLibraryScrapeMode,
  LocalLibraryType,
  LocalLibraryViewMode,
} from '../types/app';

export { LIBRARY_TYPE_META, libraryTypeIcon };

const SCRAPE_MODES: { id: LocalLibraryScrapeMode; labelKey: MessageKey; descKey: MessageKey }[] = [
  { id: 'local_only', labelKey: 'localLib.scrapeModes.local_only', descKey: 'localLib.scrapeModes.local_onlyDesc' },
  { id: 'local_first', labelKey: 'localLib.scrapeModes.local_first', descKey: 'localLib.scrapeModes.local_firstDesc' },
  { id: '', labelKey: 'localLib.scrapeModes.inherit', descKey: 'localLib.scrapeModes.inheritDesc' },
  { id: 'off', labelKey: 'localLib.scrapeModes.off', descKey: 'localLib.scrapeModes.offDesc' },
];

const BUILTIN_PROVIDERS: { id: string; label: string }[] = [
  { id: 'tmdb', label: 'TMDB' },
  { id: 'bangumi', label: 'Bangumi' },
  { id: 'tvmaze', label: 'TVmaze' },
  { id: 'itunes', label: 'Apple TV' },
];

function emptyDraft(seed?: Partial<LocalLibrary>): LocalLibrary {
  const type: LocalLibraryType = seed?.type ?? 'movie';
  return {
    id: seed?.id ?? '',
    name: seed?.name ?? '',
    type,
    folders: seed?.folders ? [...seed.folders] : [],
    pinned: seed?.pinned ?? true,
    showOnHome: seed?.showOnHome ?? true,
    viewMode: seed?.viewMode ?? (type === 'vr' ? 'backdrop' : ''),
    sortBy: seed?.sortBy ?? '',
    sortOrder: seed?.sortOrder ?? '',
    scan: { ...(seed?.scan ?? {}) },
    scrape: {
      mode: seed?.scrape?.mode ?? (type === 'vr' ? 'local_only' : 'local_first'),
      saveNfo: seed?.scrape?.saveNfo ?? 'off',
      ...(seed?.scrape ?? {}),
    },
    createdAt: seed?.createdAt ?? 0,
  };
}

interface LocalLibraryEditorProps {
  open: boolean;
  library: LocalLibrary | null;
  seed?: Partial<LocalLibrary>;
  onClose: () => void;
  onSaved?: (lib: LocalLibrary) => void;
}

export const LocalLibraryEditor: React.FC<LocalLibraryEditorProps> = ({ open, library, seed, onClose, onSaved }) => {
  const tr = useT();
  const { saveLocalLibrary, deleteLocalLibrary, settings, isDesktop, showToast } = useApp();
  const [draft, setDraft] = useState<LocalLibrary>(() => emptyDraft());
  const [manualPath, setManualPath] = useState('');
  const [excludeText, setExcludeText] = useState('');
  const [showAdvanced, setShowAdvanced] = useState(false);
  const [saving, setSaving] = useState(false);
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [error, setError] = useState('');

  const editing = Boolean(library?.id);

  useEffect(() => {
    if (!open) return;
    const next = library ? { ...library, folders: [...(library.folders ?? [])], scan: { ...(library.scan ?? {}) }, scrape: { ...(library.scrape ?? {}) } } : emptyDraft(seed);
    setDraft(next);
    setManualPath('');
    setExcludeText((next.scan.excludeDirs ?? []).join(', '));
    setShowAdvanced(
      Boolean(
        next.scrape.providers?.length ||
          next.scrape.ownSources?.length ||
          next.scrape.language ||
          next.scrape.nfoOnline !== undefined && next.scrape.nfoOnline !== null ||
          (next.scan.maxDepth && next.scan.maxDepth !== 10) ||
          next.scan.excludeDirs?.length ||
          next.scan.includeExtra ||
          next.scan.mediaInfoMode ||
          next.scan.mediaInfoDir,
      ),
    );
    setConfirmRemove(false);
    setError('');
  }, [open, library, seed]);

  const selectType = (type: LocalLibraryType) => {
    setDraft((cur) => {
      if (editing) return { ...cur, type };
      // Smart defaults when picking content type for a new library.
      const next: LocalLibrary = { ...cur, type };
      if (type === 'vr') {
        next.viewMode = 'backdrop';
        next.scrape = { ...cur.scrape, mode: 'local_only', saveNfo: 'off' };
      } else if (cur.type === 'vr' && cur.viewMode === 'backdrop') {
        next.viewMode = '';
      }
      return next;
    });
  };

  const addFolderPath = (p: string) => {
    const trimmed = p.trim();
    if (!trimmed) return;
    setDraft((cur) => {
      const key = trimmed.replace(/[\\/]+$/, '').toLowerCase();
      if (cur.folders.some((f) => f.replace(/[\\/]+$/, '').toLowerCase() === key)) return cur;
      const nextFolders = [...cur.folders, trimmed];
      let nextName = cur.name;
      if (!nextName.trim()) {
        const parts = trimmed.replace(/[/\\]+$/, '').split(/[/\\]/);
        nextName = parts[parts.length - 1] || trimmed;
      }
      return { ...cur, name: nextName, folders: nextFolders };
    });
  };

  const pickFolder = async () => {
    if (!isDesktop) return;
    try {
      const dir = await desktopBridge.pickFolder(tr('localLib.pickFolderTitle'));
      if (dir) addFolderPath(dir);
    } catch {
      // cancelled
    }
  };

  const pickMediaInfoDir = async () => {
    if (!isDesktop) return;
    try {
      const dir = await desktopBridge.pickFolder(tr('localLib.pickMediaInfoDirTitle'));
      if (dir) setDraft((cur) => ({ ...cur, scan: { ...cur.scan, mediaInfoDir: dir } }));
    } catch {
      // cancelled
    }
  };

  const removeFolder = (idx: number) => {
    setDraft((cur) => ({ ...cur, folders: cur.folders.filter((_, i) => i !== idx) }));
  };

  const toggleProvider = (id: string) => {
    setDraft((cur) => {
      const list = cur.scrape.providers ?? [];
      const next = list.includes(id) ? list.filter((x) => x !== id) : [...list, id];
      return { ...cur, scrape: { ...cur.scrape, providers: next } };
    });
  };

  const toggleOwnSource = (id: string) => {
    setDraft((cur) => {
      const list = cur.scrape.ownSources ?? [];
      const next = list.includes(id) ? list.filter((x) => x !== id) : [...list, id];
      return { ...cur, scrape: { ...cur.scrape, ownSources: next } };
    });
  };

  const submit = async () => {
    const name = draft.name.trim();
    if (!name) {
      setError(tr('localLib.namePlaceholder'));
      return;
    }
    setSaving(true);
    setError('');
    try {
      const excludeDirs = excludeText
        .split(/[,，\n]/)
        .map((s) => s.trim())
        .filter(Boolean);
      const saved = await saveLocalLibrary({
        ...draft,
        name,
        scan: {
          ...draft.scan,
          excludeDirs,
        },
      });
      onSaved?.(saved);
      onClose();
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setSaving(false);
    }
  };

  const remove = async () => {
    if (!library?.id) return;
    if (!confirmRemove) {
      setConfirmRemove(true);
      return;
    }
    setSaving(true);
    try {
      await deleteLocalLibrary(library.id);
      onClose();
    } catch (err) {
      showToast(errorMessage(err));
    } finally {
      setSaving(false);
    }
  };

  const ownSources = settings.scrapeSources ?? [];
  const nfoOnlineValue: 'inherit' | 'on' | 'off' = draft.scrape.nfoOnline === true ? 'on' : draft.scrape.nfoOnline === false ? 'off' : 'inherit';

  return (
    <Sheet
      open={open}
      onClose={() => !saving && onClose()}
      width={580}
      title={editing ? tr('localLib.editTitle') : tr('localLib.newTitle')}
      subtitle={tr('localLib.subtitle')}
      leading={
        <span className="flex h-10 w-10 items-center justify-center rounded-full" style={{ background: 'var(--accent-soft-strong)', color: 'var(--accent-ink)' }}>
          <Icon name={libraryTypeIcon(draft.type)} level="nav" size={20} />
        </span>
      }
      footer={
        <>
          {editing && (
            <Button variant={confirmRemove ? 'danger' : 'ghost'} icon="trash" disabled={saving} onClick={() => void remove()}>
              {confirmRemove ? tr('servers.confirmRemove') : tr('localLib.remove')}
            </Button>
          )}
          <div className="flex-1" />
          <Button variant="ghost" disabled={saving} onClick={onClose}>
            {tr('common.cancel')}
          </Button>
          <Button variant="primary" loading={saving} disabled={!draft.name.trim()} onClick={() => void submit()}>
            {tr('common.save')}
          </Button>
        </>
      }
    >
      <div className="space-y-5 pt-1">
        {/* Name */}
        <TextField
          label={tr('localLib.nameLabel')}
          data-autofocus
          value={draft.name}
          placeholder={tr('localLib.namePlaceholder')}
          onChange={(e) => setDraft((c) => ({ ...c, name: e.target.value }))}
          onKeyDown={(e) => e.key === 'Enter' && void submit()}
        />

        {/* Content Type */}
        <div>
          <div className="field-label mb-2">{tr('localLib.typeLabel')}</div>
          <div className="grid grid-cols-5 gap-2">
            {LIBRARY_TYPE_META.map((item) => {
              const active = draft.type === item.id;
              return (
                <button
                  key={item.id}
                  type="button"
                  onClick={() => selectType(item.id)}
                  className="ease-ui flex flex-col items-center gap-1.5 rounded-[12px] px-2 py-2.5 text-center"
                  style={{
                    background: active ? 'var(--accent-soft-strong)' : 'var(--ctl-base)',
                    color: active ? 'var(--accent-ink)' : 'var(--ink-2)',
                    boxShadow: active ? 'inset 0 0 0 1.5px var(--accent)' : 'inset 0 0 0 1px transparent',
                  }}
                >
                  <Icon name={item.icon} size={18} still />
                  <span className="t-xs font-semibold">{tr(item.labelKey)}</span>
                </button>
              );
            })}
          </div>
          <p className="t-xs mt-1.5" style={{ color: 'var(--ink-3)' }}>
            {tr(LIBRARY_TYPE_META.find((x) => x.id === draft.type)?.descKey ?? 'localLib.types.mixedDesc')}
          </p>
        </div>

        {/* Folders */}
        <div>
          <div className="mb-2 flex items-center justify-between gap-2">
            <div>
              <div className="field-label">{tr('localLib.foldersLabel')}</div>
              <div className="t-xs" style={{ color: 'var(--ink-3)' }}>
                {tr('localLib.foldersHint')}
              </div>
            </div>
            {isDesktop && (
              <Button size="sm" icon="folder-plus" onClick={() => void pickFolder()}>
                {tr('localLib.addFolder')}
              </Button>
            )}
          </div>

          {draft.folders.length === 0 ? (
            <div className="t-xs rounded-[12px] px-3.5 py-4 text-center" style={{ background: 'var(--bg-sunken)', color: 'var(--ink-3)' }}>
              {tr('localLib.foldersEmpty')}
            </div>
          ) : (
            <div className="space-y-1.5">
              {draft.folders.map((folder, idx) => (
                <div key={`${folder}-${idx}`} className="flex items-center gap-2 rounded-[10px] py-1.5 pr-1.5 pl-3" style={{ background: 'var(--bg-sunken)' }}>
                  <span style={{ color: 'var(--ink-3)' }}>
                    <Icon name="folder" size={15} still />
                  </span>
                  <span className="t-xs t-mono min-w-0 flex-1 truncate" title={folder}>
                    {folder}
                  </span>
                  <IconButton glyph="x" label={tr('common.remove')} size="xs" tone="ghost" onClick={() => removeFolder(idx)} />
                </div>
              ))}
            </div>
          )}

          {/* Manual path entry (for UNC paths or browser preview) */}
          <div className="mt-2 flex gap-2">
            <div className="min-w-0 flex-1">
              <TextField
                mono
                value={manualPath}
                placeholder={tr('localLib.addFolderManualPlaceholder')}
                onChange={(e) => setManualPath(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' && manualPath.trim()) {
                    e.preventDefault();
                    addFolderPath(manualPath);
                    setManualPath('');
                  }
                }}
              />
            </div>
            <Button
              size="sm"
              disabled={!manualPath.trim()}
              onClick={() => {
                addFolderPath(manualPath);
                setManualPath('');
              }}
            >
              {tr('common.add')}
            </Button>
          </div>
        </div>

        {/* Scrape Strategy */}
        <div className="space-y-2.5">
          <div className="field-label">{tr('localLib.scrapeModeLabel')}</div>
          <div className="grid grid-cols-2 gap-2">
            {SCRAPE_MODES.map((m) => {
              const active = (draft.scrape.mode ?? '') === m.id;
              return (
                <button
                  key={m.id || 'inherit'}
                  type="button"
                  onClick={() =>
                    setDraft((c) => ({
                      ...c,
                      scrape: {
                        ...c.scrape,
                        mode: m.id,
                        saveNfo: m.id === 'local_only' && !c.scrape.saveNfo ? 'off' : c.scrape.saveNfo,
                      },
                    }))
                  }
                  className="ease-ui flex flex-col items-start rounded-[12px] p-3 text-left"
                  style={{
                    background: active ? 'var(--accent-soft-strong)' : 'var(--ctl-base)',
                    boxShadow: active ? 'inset 0 0 0 1.5px var(--accent)' : 'inset 0 0 0 1px transparent',
                  }}
                >
                  <span className="t-xs font-semibold" style={{ color: active ? 'var(--accent-ink)' : 'var(--ink-1)' }}>
                    {tr(m.labelKey)}
                  </span>
                  <span className="t-xs mt-0.5 leading-[1.45]" style={{ color: 'var(--ink-3)' }}>
                    {tr(m.descKey)}
                  </span>
                </button>
              );
            })}
          </div>
        </div>

        {/* Display & Toggles */}
        <div className="space-y-3 rounded-[14px] p-3.5" style={{ background: 'var(--bg-sunken)' }}>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <span className="t-xs font-medium">{tr('localLib.defaultViewLabel')}</span>
            <Segmented<LocalLibraryViewMode>
              size="sm"
              value={draft.viewMode ?? ''}
              onChange={(viewMode) => setDraft((c) => ({ ...c, viewMode }))}
              options={[
                { value: '', label: tr('localLib.views.auto') },
                { value: 'poster', label: tr('localLib.views.poster') },
                { value: 'backdrop', label: tr('localLib.views.backdrop') },
                { value: 'folder', label: tr('localLib.views.folder') },
                { value: 'list', label: tr('localLib.views.list') },
              ]}
            />
          </div>

          <div className="flex flex-wrap items-center justify-between gap-2">
            <span className="t-xs font-medium">{tr('localLib.rescanLabel')}</span>
            <Segmented<LocalLibraryRescan>
              size="sm"
              value={draft.scan.rescan ?? ''}
              onChange={(rescan) => setDraft((c) => ({ ...c, scan: { ...c.scan, rescan } }))}
              options={[
                { value: '', label: tr('localLib.rescan.start') },
                { value: '12h', label: tr('localLib.rescan.12h') },
                { value: '24h', label: tr('localLib.rescan.24h') },
                { value: 'manual', label: tr('localLib.rescan.manual') },
              ]}
            />
          </div>

          <div className="flex items-center justify-between gap-3">
            <span className="t-xs font-medium">{tr('localLib.pinnedLabel')}</span>
            <Switch size="sm" checked={draft.pinned} onChange={(pinned) => setDraft((c) => ({ ...c, pinned }))} ariaLabel={tr('localLib.pinnedLabel')} />
          </div>
          <div className="flex items-center justify-between gap-3">
            <span className="t-xs font-medium">{tr('localLib.showOnHomeLabel')}</span>
            <Switch size="sm" checked={draft.showOnHome} onChange={(showOnHome) => setDraft((c) => ({ ...c, showOnHome }))} ariaLabel={tr('localLib.showOnHomeLabel')} />
          </div>
        </div>

        {/* Collapsible Advanced Options */}
        <div>
          <button
            type="button"
            className="t-xs flex items-center gap-1.5 font-semibold"
            style={{ color: 'var(--ink-2)' }}
            onClick={() => setShowAdvanced((v) => !v)}
          >
            <span style={{ transform: showAdvanced ? 'rotate(90deg)' : undefined, transition: 'transform 0.18s ease' }}>
              <Glyph name="chevron-right" size={13} />
            </span>
            {tr('localLib.advancedToggle')}
          </button>

          {showAdvanced && (
            <div className="mt-3 space-y-3.5 rounded-[14px] p-3.5" style={{ background: 'var(--bg-sunken)' }}>
              {draft.scrape.mode !== 'off' && draft.scrape.mode !== 'local_only' && (
                <>
                  <div>
                    <div className="t-xs mb-1.5 font-medium" style={{ color: 'var(--ink-2)' }}>
                      {tr('localLib.providersLabel')}
                    </div>
                    <div className="flex flex-wrap gap-1.5">
                      {BUILTIN_PROVIDERS.map((p) => {
                        const on = (draft.scrape.providers ?? []).includes(p.id);
                        return (
                          <button
                            key={p.id}
                            type="button"
                            className="btn"
                            data-size="sm"
                            style={on ? { background: 'var(--accent)', color: 'var(--accent-fg)' } : undefined}
                            onClick={() => toggleProvider(p.id)}
                          >
                            {p.label}
                          </button>
                        );
                      })}
                    </div>
                  </div>

                  {ownSources.length > 0 && (
                    <div>
                      <div className="t-xs mb-1.5 font-medium" style={{ color: 'var(--ink-2)' }}>
                        {tr('localLib.ownSourcesLabel')}
                      </div>
                      <div className="flex flex-wrap gap-1.5">
                        {ownSources.map((s) => {
                          const on = (draft.scrape.ownSources ?? []).includes(s.id);
                          return (
                            <button
                              key={s.id}
                              type="button"
                              className="btn"
                              data-size="sm"
                              style={on ? { background: 'var(--accent)', color: 'var(--accent-fg)' } : undefined}
                              onClick={() => toggleOwnSource(s.id)}
                            >
                              {s.name || s.url}
                            </button>
                          );
                        })}
                      </div>
                    </div>
                  )}

                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <span className="t-xs font-medium">{tr('localLib.nfoOnlineLabel')}</span>
                    <Segmented<'inherit' | 'off' | 'on'>
                      size="sm"
                      value={nfoOnlineValue}
                      onChange={(v) => setDraft((c) => ({ ...c, scrape: { ...c.scrape, nfoOnline: v === 'inherit' ? null : v === 'on' } }))}
                      options={[
                        { value: 'inherit', label: tr('localLib.nfoOnline.inherit') },
                        { value: 'off', label: tr('localLib.nfoOnline.off') },
                        { value: 'on', label: tr('localLib.nfoOnline.on') },
                      ]}
                    />
                  </div>

                  <TextField
                    label={tr('localLib.languageLabel')}
                    value={draft.scrape.language ?? ''}
                    placeholder={tr('localLib.languagePlaceholder')}
                    onChange={(e) => setDraft((c) => ({ ...c, scrape: { ...c.scrape, language: e.target.value } }))}
                  />
                </>
              )}

              <div className="flex flex-wrap items-center justify-between gap-2">
                <span className="t-xs font-medium">{tr('localLib.saveNfoLabel')}</span>
                <Segmented<LocalLibrarySaveNfo>
                  size="sm"
                  value={draft.scrape.saveNfo ?? ''}
                  onChange={(saveNfo) => setDraft((c) => ({ ...c, scrape: { ...c.scrape, saveNfo } }))}
                  options={[
                    { value: '', label: tr('localLib.saveNfo.inherit') },
                    { value: 'off', label: tr('localLib.saveNfo.off') },
                    { value: 'on', label: tr('localLib.saveNfo.on') },
                  ]}
                />
              </div>

              <div className="space-y-2">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="t-xs font-medium">{tr('localLib.mediaInfoLabel')}</span>
                  <Segmented<LocalLibraryMediaInfoMode>
                    size="sm"
                    value={draft.scan.mediaInfoMode ?? ''}
                    onChange={(mediaInfoMode) => setDraft((c) => ({ ...c, scan: { ...c.scan, mediaInfoMode } }))}
                    options={[
                      { value: '', label: tr('localLib.mediaInfo.cache') },
                      { value: 'persist', label: tr('localLib.mediaInfo.persist') },
                      { value: 'restore', label: tr('localLib.mediaInfo.restore') },
                      { value: 'off', label: tr('localLib.mediaInfo.off') },
                    ]}
                  />
                </div>
                <p className="t-xs leading-[1.45]" style={{ color: 'var(--ink-3)' }}>
                  {tr(
                    draft.scan.mediaInfoMode === 'persist'
                      ? 'localLib.mediaInfo.persistDesc'
                      : draft.scan.mediaInfoMode === 'restore'
                        ? 'localLib.mediaInfo.restoreDesc'
                        : draft.scan.mediaInfoMode === 'off'
                          ? 'localLib.mediaInfo.offDesc'
                          : 'localLib.mediaInfo.cacheDesc',
                  )}
                </p>
                {draft.scan.mediaInfoMode !== 'off' && (
                  <div className="flex items-end gap-2">
                    <div className="min-w-0 flex-1">
                      <TextField
                        mono
                        label={tr('localLib.mediaInfoDirLabel')}
                        value={draft.scan.mediaInfoDir ?? ''}
                        placeholder={tr('localLib.mediaInfoDirPlaceholder')}
                        onChange={(e) => setDraft((c) => ({ ...c, scan: { ...c.scan, mediaInfoDir: e.target.value } }))}
                      />
                    </div>
                    {isDesktop && (
                      <Button size="sm" icon="folder" onClick={() => void pickMediaInfoDir()}>
                        {tr('settings.fonts.choose')}
                      </Button>
                    )}
                  </div>
                )}
              </div>

              <div className="grid grid-cols-2 gap-3">
                <TextField
                  label={tr('localLib.maxDepthLabel')}
                  type="number"
                  min={1}
                  max={32}
                  value={String(draft.scan.maxDepth || 10)}
                  onChange={(e) => setDraft((c) => ({ ...c, scan: { ...c.scan, maxDepth: Math.max(1, Math.min(32, Number(e.target.value) || 10)) } }))}
                />
                <TextField
                  label={tr('localLib.excludeDirsLabel')}
                  value={excludeText}
                  placeholder={tr('localLib.excludeDirsPlaceholder')}
                  onChange={(e) => setExcludeText(e.target.value)}
                />
              </div>

              <div className="flex items-center justify-between gap-3">
                <span className="t-xs font-medium">{tr('localLib.includeExtraLabel')}</span>
                <Switch
                  size="sm"
                  checked={Boolean(draft.scan.includeExtra)}
                  onChange={(includeExtra) => setDraft((c) => ({ ...c, scan: { ...c.scan, includeExtra } }))}
                  ariaLabel={tr('localLib.includeExtraLabel')}
                />
              </div>
            </div>
          )}
        </div>

        {error && (
          <div role="alert" className="t-xs" style={{ color: 'var(--err)' }}>
            {error}
          </div>
        )}
      </div>
    </Sheet>
  );
};

export default LocalLibraryEditor;
