import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { SettingGroup, IconButton } from './ui/Primitives';
import { useT } from '../i18n';
import { isMacOS } from '../lib/bridge';
import { PLAYER_ACTIONS, eventSpec, formatSpec, isOverridden, keysFor, mouseSpec, normalizeSpec, wheelSpec, type ShortcutAction } from '../lib/shortcuts';

interface Props {
  /** action id → key specs the user bound; missing actions use the defaults. */
  overrides: Record<string, string[]> | undefined;
  onChange: (next: Record<string, string[]>) => void;
  onToast: (msg: string) => void;
}

const GROUPS: { id: ShortcutAction['group']; labelKey: 'settings.shortcuts.groupPlayback' | 'settings.shortcuts.groupPictureAudio' | 'settings.shortcuts.groupMenus' }[] = [
  { id: 'playback', labelKey: 'settings.shortcuts.groupPlayback' },
  { id: 'pictureAudio', labelKey: 'settings.shortcuts.groupPictureAudio' },
  { id: 'menus', labelKey: 'settings.shortcuts.groupMenus' },
];

const MAX_KEYS = 3;

/**
 * 设置 › 快捷键: every player action's keys, editable in place. Clicking a
 * key records the next key press as its new binding; a key already bound
 * elsewhere moves to this action (the toast says which action it left).
 */
export const ShortcutSettings: React.FC<Props> = ({ overrides, onChange, onToast }) => {
  const tr = useT();
  // The slot being recorded: action id, and the index being replaced (the
  // keys' length = append).
  const [rec, setRec] = useState<{ id: string; index: number } | null>(null);
  const overridesRef = useRef(overrides);
  overridesRef.current = overrides;

  const withCopy = useCallback(
    (mut: (next: Record<string, string[]>) => void) => {
      const next: Record<string, string[]> = {};
      for (const [id, keys] of Object.entries(overridesRef.current ?? {})) next[id] = [...keys];
      mut(next);
      onChange(next);
    },
    [onChange],
  );

  useEffect(() => {
    if (!rec) return;
    // One recording closes on the first accepted input; wheel momentum can
    // keep firing events before React cleans this effect up.
    let committed = false;
    // Applies the recorded spec to the slot; shared by keyboard, wheel and mouse input.
    const assign = (spec: string, isKey: boolean): void => {
      if (committed) return;
      // 0–9 alone stay the player's jump by percentage.
      if (isKey && !spec.includes('+') && /^[0-9]$/.test(spec)) {
        onToast(tr('settings.shortcuts.digitReserved'));
        return;
      }
      const target = PLAYER_ACTIONS.find((a) => a.id === rec.id);
      if (!target) {
        setRec(null);
        return;
      }
      const norm = normalizeSpec(spec);
      const next: Record<string, string[]> = {};
      for (const [id, keys] of Object.entries(overridesRef.current ?? {})) next[id] = [...keys];
      // A key belongs to one action: take it away from whichever had it.
      for (const a of PLAYER_ACTIONS) {
        if (a.id === target.id) continue;
        const keys = keysFor(overridesRef.current, a);
        if (!keys.includes(norm)) continue;
        next[a.id] = keys.filter((k) => k !== norm);
        onToast(tr('settings.shortcuts.reassigned', { key: formatSpec(norm), action: tr(a.labelKey) }));
      }
      const cur = keysFor(overridesRef.current, target).filter((k) => k !== norm);
      const at = Math.max(0, Math.min(rec.index, cur.length));
      const bound = [...cur.slice(0, at), norm, ...cur.slice(at)];
      if (bound.length > MAX_KEYS) {
        bound.length = MAX_KEYS;
        onToast(tr('settings.shortcuts.maxKeys'));
      }
      next[target.id] = bound;
      committed = true;
      onChange(next);
      setRec(null);
    };
    const onKey = (e: KeyboardEvent) => {
      e.preventDefault();
      e.stopPropagation();
      if (e.key === 'Escape' && !e.ctrlKey && !e.metaKey && !e.altKey && !e.shiftKey) {
        setRec(null);
        return;
      }
      if (e.repeat) return;
      const spec = eventSpec(e);
      if (!spec) return; // a modifier on its own: keep waiting
      assign(spec, true);
    };
    const onWheel = (e: WheelEvent) => {
      // Keep the settings page from scrolling while capturing the direction.
      e.preventDefault();
      e.stopPropagation();
      const spec = wheelSpec(e);
      if (!spec) return;
      assign(spec, false);
    };
    const onMouseDown = (e: MouseEvent) => {
      const spec = mouseSpec(e);
      if (!spec) return; // left/right click keep their fixed gestures
      e.preventDefault();
      e.stopPropagation();
      assign(spec, false);
    };
    window.addEventListener('keydown', onKey, true);
    window.addEventListener('wheel', onWheel, { capture: true, passive: false });
    window.addEventListener('mousedown', onMouseDown, true);
    return () => {
      window.removeEventListener('keydown', onKey, true);
      window.removeEventListener('wheel', onWheel, true);
      window.removeEventListener('mousedown', onMouseDown, true);
    };
  }, [rec, onChange, onToast, tr]);

  // Esc while recording is handled above; leaving the page clears it.
  useEffect(() => () => setRec(null), []);

  const removeKey = (action: ShortcutAction, spec: string) => {
    withCopy((next) => {
      next[action.id] = keysFor(overridesRef.current, action).filter((k) => k !== spec);
    });
  };

  const resetAction = (action: ShortcutAction) => {
    withCopy((next) => {
      delete next[action.id];
    });
  };

  const rowsByGroup = useMemo(() => {
    const out: Record<ShortcutAction['group'], ShortcutAction[]> = { playback: [], pictureAudio: [], menus: [] };
    for (const a of PLAYER_ACTIONS) out[a.group].push(a);
    return out;
  }, []);

  return (
    <>
      {GROUPS.map((g) => (
        <SettingGroup key={g.id} title={tr(g.labelKey)}>
          <div className="p-1.5">
            {rowsByGroup[g.id].map((action) => {
              const keys = keysFor(overrides, action);
              const label = tr(action.labelKey);
              const recordingHere = rec?.id === action.id;
              return (
                <div
                  key={action.id}
                  className="flex min-h-10 items-center justify-between gap-4 rounded-[10px] px-3 py-1"
                  data-setting={label}
                  data-setting-desc={keys.map(formatSpec).join('  ')}
                  data-setting-icon="text-cursor"
                >
                  <span className="t-base">{label}</span>
                  <span className="flex shrink-0 items-center gap-1.5">
                    {keys.length === 0 && !recordingHere && <span className="t-xs opacity-50">{tr('settings.shortcuts.unbound')}</span>}
                    {keys.map((spec, i) => {
                      const being = recordingHere && rec?.index === i;
                      return (
                        <span key={spec} className="inline-flex items-center gap-0.5">
                          <button
                            type="button"
                            className={`kbd-key ${being ? 'ring-2 ring-[var(--accent)]' : ''}`}
                            aria-label={`${label}: ${formatSpec(spec)}`}
                            data-recording={being ? 'true' : undefined}
                            onClick={() => setRec(being ? null : { id: action.id, index: i })}
                          >
                            {being ? tr('settings.shortcuts.recording') : formatSpec(spec)}
                          </button>
                          {!being && <IconButton glyph="x" label={tr('settings.shortcuts.removeKey')} size="xs" onClick={() => removeKey(action, spec)} />}
                        </span>
                      );
                    })}
                    {recordingHere && rec !== null && rec.index >= keys.length && (
                      <button type="button" className="kbd-key ring-2 ring-[var(--accent)]" onClick={() => setRec(null)}>
                        {tr('settings.shortcuts.recording')}
                      </button>
                    )}
                    {!recordingHere && keys.length < MAX_KEYS && (
                      <IconButton glyph="plus" label={tr('settings.shortcuts.addKey')} size="xs" onClick={() => setRec({ id: action.id, index: keys.length })} />
                    )}
                    {isOverridden(overrides, action) && <IconButton glyph="restore" label={tr('settings.shortcuts.resetAction')} size="xs" onClick={() => resetAction(action)} />}
                  </span>
                </div>
              );
            })}
            {g.id === 'playback' && <p className="t-xs px-3 pt-1 pb-2 opacity-60">{tr('settings.shortcuts.editHint')}</p>}
          </div>
        </SettingGroup>
      ))}
      <SettingGroup title={tr('settings.shortcuts.groupFixed')}>
        <div className="p-1.5">
          {(
            [
              [['0 – 9'], tr('settings.shortcuts.jumpPercent')],
              [['Enter', 'Alt Enter'], tr('settings.shortcuts.toggleFullscreen')],
              [['Esc'], tr('settings.shortcuts.escClose')],
              [[tr('settings.shortcuts.keyDoubleClick')], tr('settings.shortcuts.toggleFullscreen')],
              [[tr('settings.shortcuts.keyRightClick')], tr('settings.shortcuts.playPause')],
              [[tr('settings.shortcuts.keyScroll')], tr('settings.shortcuts.volume')],
              ...(isMacOS() ? [] : [[['PrtSc'], tr('settings.shortcuts.screenshot')] as [string[], string]]),
            ] as [string[], string][]
          ).map(([keys, what]) => (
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