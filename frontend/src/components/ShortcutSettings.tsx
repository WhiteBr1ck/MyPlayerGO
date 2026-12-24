import React, { useEffect, useRef, useState } from 'react';
import { Button, IconButton, SettingGroup } from './ui/Primitives';
import { useT } from '../i18n';
import { isLinux, isMacOS } from '../lib/bridge';
import { holdBack } from '../lib/back';
import { PLAYER_ACTIONS, bindKeys, eventSpec, formatSpec, isOverridden, keysFor, mouseSpec, normalizeSpec, systemKey, wheelSpec, type ShortcutAction } from '../lib/shortcuts';

interface Props {
  /** Action id → the keys the user gave it; the others have their defaults. */
  overrides: Record<string, string[]> | undefined;
  onChange: (next: Record<string, string[]>) => void;
  onToast: (msg: string) => void;
}

const GROUPS = [
  { id: 'playback', labelKey: 'settings.shortcuts.groupPlayback' },
  { id: 'pictureAudio', labelKey: 'settings.shortcuts.groupPictureAudio' },
  { id: 'menus', labelKey: 'settings.shortcuts.groupMenus' },
] as const;

const MAX_KEYS = 3;

/**
 * 设置 › 快捷键: the player's keys, changed in place. A click on a key records
 * the next key, wheel turn or mouse button in its stead; one that another
 * action had moves here (a toast says from where).
 */
export const ShortcutSettings: React.FC<Props> = ({ overrides, onChange, onToast }) => {
  const tr = useT();
  // The key being recorded: its action and place (past the last: a new one).
  const [rec, setRec] = useState<{ action: ShortcutAction; index: number } | null>(null);
  const live = useRef({ overrides, onChange, onToast, tr });
  live.current = { overrides, onChange, onToast, tr };

  const set = (action: ShortcutAction, keys: string[] | null) => {
    const { overrides: now, onChange: save, onToast: say, tr: text } = live.current;
    const { next, from } = bindKeys(now, action, keys);
    if (from.length) say(text('settings.shortcuts.reassigned', { key: formatSpec(from[0].key), action: text(from[0].action.labelKey) }));
    save(next);
  };

  useEffect(() => {
    if (!rec) return;
    // The wheel runs on for a while: only the first turn counts.
    let done = false;
    const assign = (spec: string) => {
      if (done) return;
      const { overrides: now, onToast: say, tr: text } = live.current;
      const key = normalizeSpec(spec);
      if (/^[0-9]$/.test(key)) return say(text('settings.shortcuts.digitReserved'));
      if (systemKey(key)) return say(text('settings.shortcuts.systemKey', { key: formatSpec(key) }));
      done = true;
      const keys = keysFor(now, rec.action);
      const at = keys.indexOf(key);
      // Its own key again: nothing changes (or the other one goes).
      if (at !== rec.index) {
        keys[rec.index] = key;
        set(rec.action, keys.filter((k, i) => k !== key || i === rec.index));
      }
      setRec(null);
    };
    const stop = (e: Event) => {
      e.preventDefault();
      e.stopImmediatePropagation();
    };
    const onKey = (e: KeyboardEvent) => {
      stop(e);
      if (e.key === 'Escape') return setRec(null);
      const spec = e.repeat ? null : eventSpec(e);
      if (spec) assign(spec);
    };
    const onWheel = (e: WheelEvent) => {
      stop(e);
      const spec = wheelSpec(e);
      if (spec) assign(spec);
    };
    const onDown = (e: MouseEvent) => {
      if (mouseSpec(e)) stop(e);
      else if (!(e.target as HTMLElement).closest('[data-recording]')) setRec(null);
    };
    // On release: a side button goes "back" then, which must find us here.
    const onUp = (e: MouseEvent) => {
      const spec = mouseSpec(e);
      if (!spec) return;
      stop(e);
      assign(spec);
    };
    const cancel = () => setRec(null);
    holdBack(true);
    window.addEventListener('keydown', onKey, true);
    window.addEventListener('wheel', onWheel, { capture: true, passive: false });
    window.addEventListener('mousedown', onDown, true);
    window.addEventListener('mouseup', onUp, true);
    window.addEventListener('blur', cancel);
    return () => {
      holdBack(false);
      window.removeEventListener('keydown', onKey, true);
      window.removeEventListener('wheel', onWheel, true);
      window.removeEventListener('mousedown', onDown, true);
      window.removeEventListener('mouseup', onUp, true);
      window.removeEventListener('blur', cancel);
    };
  }, [rec]);

  const fixed: [string[], string][] = [
    [['0 – 9'], tr('settings.shortcuts.jumpPercent')],
    [['Enter'], tr('settings.shortcuts.toggleFullscreen')],
    [[tr('settings.shortcuts.keyDoubleClick')], tr('settings.shortcuts.toggleFullscreen')],
    [[tr('settings.shortcuts.keyRightClick')], tr('settings.shortcuts.playPause')],
    [[tr('settings.shortcuts.keyScroll')], tr('settings.shortcuts.volume')],
    [['Esc'], tr('settings.shortcuts.escClose')],
    [['S'], tr('skip.shortcut')],
    isMacOS() ? [['⌘W'], tr('settings.shortcuts.closePlayer')] : [['PrtSc'], tr('settings.shortcuts.screenshot')],
  ];
  if (isLinux()) fixed.pop(); // the desktop's own there (systemKey)
  const chip = (action: ShortcutAction, index: number, spec?: string) => {
    const on = rec?.action.id === action.id && rec.index === index;
    return (
      <button key={spec ?? 'new'} type="button" className="kbd-key sc-key" data-recording={on || undefined} aria-label={spec ? `${tr(action.labelKey)}: ${formatSpec(spec)}` : undefined} onClick={() => setRec(on ? null : { action, index })}>
        {on ? tr('settings.shortcuts.recording') : formatSpec(spec ?? '')}
      </button>
    );
  };

  return (
    <>
      {GROUPS.map((g, gi) => (
        <SettingGroup
          key={g.id}
          title={tr(g.labelKey)}
          action={
            gi === 0 && PLAYER_ACTIONS.some((a) => isOverridden(overrides, a)) ? (
              <Button size="sm" onClick={() => onChange({})}>
                {tr('settings.shortcuts.resetAll')}
              </Button>
            ) : undefined
          }
        >
          <div className="p-1.5">
            {gi === 0 && (
              <p className="t-xs px-3 pt-1.5 pb-1" style={{ color: 'var(--ink-3)' }}>
                {tr('settings.shortcuts.editHint')}
              </p>
            )}
            {PLAYER_ACTIONS.filter((a) => a.group === g.id).map((action) => {
              const keys = keysFor(overrides, action);
              const label = tr(action.labelKey);
              const recording = rec?.action.id === action.id;
              return (
                <div key={action.id} className="sc-row flex min-h-10 items-center justify-between gap-4 rounded-[10px] px-3 py-1" data-setting={label} data-setting-desc={keys.map(formatSpec).join('  ')} data-setting-icon="text-cursor">
                  <span className="t-base">{label}</span>
                  <span className="flex shrink-0 items-center gap-1.5">
                    {!recording && (
                      <span className="sc-tools flex items-center gap-0.5">
                        {isOverridden(overrides, action) && <IconButton glyph="restore" label={tr('settings.shortcuts.resetAction')} size="xs" onClick={() => set(action, null)} />}
                        {keys.length < MAX_KEYS && <IconButton glyph="plus" label={tr('settings.shortcuts.addKey')} size="xs" onClick={() => setRec({ action, index: keys.length })} />}
                      </span>
                    )}
                    {keys.length === 0 && !recording && (
                      <span className="t-xs" style={{ color: 'var(--ink-3)' }}>
                        {tr('settings.shortcuts.unbound')}
                      </span>
                    )}
                    {keys.map((spec, i) => (
                      <span key={spec} className="sc-slot relative inline-flex">
                        {chip(action, i, spec)}
                        {!recording && (
                          <button type="button" className="sc-x" aria-label={`${tr('settings.shortcuts.removeKey')}: ${formatSpec(spec)}`} onClick={() => set(action, keys.filter((k) => k !== spec))}>
                            <svg viewBox="0 0 8 8" width="7" height="7" aria-hidden="true">
                              <path d="M1 1l6 6M7 1L1 7" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" />
                            </svg>
                          </button>
                        )}
                      </span>
                    ))}
                    {recording && rec.index >= keys.length && chip(action, keys.length)}
                  </span>
                </div>
              );
            })}
          </div>
        </SettingGroup>
      ))}
      <SettingGroup title={tr('settings.shortcuts.groupFixed')}>
        <div className="p-1.5">
          {fixed.map(([keys, what]) => (
            <div key={what + keys.join()} className="flex h-10 items-center justify-between gap-4 rounded-[10px] px-3" data-setting={what} data-setting-desc={keys.join('  ')} data-setting-icon="text-cursor">
              <span className="t-base">{what}</span>
              <span className="flex shrink-0 items-center gap-1.5">
                {keys.map((k) => (
                  <kbd key={k} className="kbd-key">
                    {k}
                  </kbd>
                ))}
              </span>
            </div>
          ))}
        </div>
      </SettingGroup>
    </>
  );
};
