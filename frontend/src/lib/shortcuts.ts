import { isLinux, isMacOS } from './bridge';
import { t } from '../i18n';

/**
 * 播放器快捷键. Actions the player's keyboard handler knows, each with its
 * default keys. A key spec is "Mod+s" (Mod = Cmd on macOS, Ctrl elsewhere),
 * "Shift+h", "ArrowLeft", "Space" and so on — modifiers in a fixed order,
 * then the key. Users override an action's keys in 设置 › 快捷键; the
 * override is saved as action id → specs.
 */
export interface ShortcutAction {
  id: string;
  group: 'playback' | 'pictureAudio' | 'menus';
  labelKey:
    | 'settings.shortcuts.playPause'
    | 'settings.shortcuts.seekBack'
    | 'settings.shortcuts.seekForward'
    | 'settings.shortcuts.seekBackFast'
    | 'settings.shortcuts.seekForwardFast'
    | 'settings.shortcuts.speedDown'
    | 'settings.shortcuts.speedUp'
    | 'settings.shortcuts.speedReset'
    | 'settings.shortcuts.frameBack'
    | 'settings.shortcuts.frameForward'
    | 'settings.shortcuts.onTop'
    | 'settings.shortcuts.prevChapter'
    | 'settings.shortcuts.nextChapter'
    | 'settings.shortcuts.prevFile'
    | 'settings.shortcuts.nextFile'
    | 'settings.shortcuts.playlist'
    | 'settings.shortcuts.fromStart'
    | 'settings.shortcuts.toEnd'
    | 'settings.shortcuts.volumeUp'
    | 'settings.shortcuts.volumeDown'
    | 'settings.shortcuts.mute'
    | 'settings.shortcuts.toggleFullscreen'
    | 'settings.shortcuts.screenshot'
    | 'settings.shortcuts.closePlayer'
    | 'settings.shortcuts.subtitle'
    | 'settings.shortcuts.audio'
    | 'settings.shortcuts.pictureHdr'
    | 'settings.shortcuts.aspect'
    | 'settings.shortcuts.chapters'
    | 'settings.shortcuts.mediaInfo'
    | 'settings.shortcuts.danmaku'
    | 'settings.shortcuts.hdrAnalysis'
    | 'settings.shortcuts.videoStats'
    | 'settings.shortcuts.loopAB';
  defaults: string[];
}

export const PLAYER_ACTIONS: ShortcutAction[] = ([
  // 播放
  { id: 'playPause', group: 'playback', labelKey: 'settings.shortcuts.playPause', defaults: ['Space', 'k'] },
  { id: 'seekBack', group: 'playback', labelKey: 'settings.shortcuts.seekBack', defaults: ['ArrowLeft', 'j'] },
  { id: 'seekForward', group: 'playback', labelKey: 'settings.shortcuts.seekForward', defaults: ['ArrowRight', 'l'] },
  { id: 'seekBackFast', group: 'playback', labelKey: 'settings.shortcuts.seekBackFast', defaults: ['Shift+ArrowLeft'] },
  { id: 'seekForwardFast', group: 'playback', labelKey: 'settings.shortcuts.seekForwardFast', defaults: ['Shift+ArrowRight'] },
  { id: 'speedDown', group: 'playback', labelKey: 'settings.shortcuts.speedDown', defaults: ['['] },
  { id: 'speedUp', group: 'playback', labelKey: 'settings.shortcuts.speedUp', defaults: [']'] },
  { id: 'speedReset', group: 'playback', labelKey: 'settings.shortcuts.speedReset', defaults: ['Backspace'] },
  { id: 'frameBack', group: 'playback', labelKey: 'settings.shortcuts.frameBack', defaults: [','] },
  { id: 'frameForward', group: 'playback', labelKey: 'settings.shortcuts.frameForward', defaults: ['.'] },
  { id: 'chapterPrev', group: 'playback', labelKey: 'settings.shortcuts.prevChapter', defaults: ['PageUp', 'p'] },
  { id: 'chapterNext', group: 'playback', labelKey: 'settings.shortcuts.nextChapter', defaults: ['PageDown', 'n'] },
  { id: 'prevFile', group: 'playback', labelKey: 'settings.shortcuts.prevFile', defaults: ['Shift+p'] },
  { id: 'nextFile', group: 'playback', labelKey: 'settings.shortcuts.nextFile', defaults: ['Shift+n'] },
  { id: 'loopAB', group: 'playback', labelKey: 'settings.shortcuts.loopAB', defaults: ['b'] },
  { id: 'jumpStart', group: 'playback', labelKey: 'settings.shortcuts.fromStart', defaults: ['Home'] },
  { id: 'jumpEnd', group: 'playback', labelKey: 'settings.shortcuts.toEnd', defaults: ['End'] },
  // 画面与声音
  { id: 'volumeUp', group: 'pictureAudio', labelKey: 'settings.shortcuts.volumeUp', defaults: ['ArrowUp'] },
  { id: 'volumeDown', group: 'pictureAudio', labelKey: 'settings.shortcuts.volumeDown', defaults: ['ArrowDown'] },
  { id: 'mute', group: 'pictureAudio', labelKey: 'settings.shortcuts.mute', defaults: ['m'] },
  { id: 'fullscreen', group: 'pictureAudio', labelKey: 'settings.shortcuts.toggleFullscreen', defaults: ['f'] },
  { id: 'onTop', group: 'pictureAudio', labelKey: 'settings.shortcuts.onTop', defaults: ['t'] },
  { id: 'screenshot', group: 'pictureAudio', labelKey: 'settings.shortcuts.screenshot', defaults: ['Mod+s'] },
  { id: 'close', group: 'pictureAudio', labelKey: 'settings.shortcuts.closePlayer', defaults: ['Mod+w'] },
  // 播放器菜单
  { id: 'panelSubtitle', group: 'menus', labelKey: 'settings.shortcuts.subtitle', defaults: ['s'] },
  { id: 'panelAudio', group: 'menus', labelKey: 'settings.shortcuts.audio', defaults: ['a'] },
  { id: 'panelPicture', group: 'menus', labelKey: 'settings.shortcuts.pictureHdr', defaults: ['h'] },
  { id: 'panelAspect', group: 'menus', labelKey: 'settings.shortcuts.aspect', defaults: ['r'] },
  { id: 'panelChapters', group: 'menus', labelKey: 'settings.shortcuts.chapters', defaults: ['c'] },
  { id: 'panelInfo', group: 'menus', labelKey: 'settings.shortcuts.mediaInfo', defaults: ['i'] },
  { id: 'panelPlaylist', group: 'menus', labelKey: 'settings.shortcuts.playlist', defaults: ['q'] },
  { id: 'panelDanmaku', group: 'menus', labelKey: 'settings.shortcuts.danmaku', defaults: ['d'] },
  { id: 'hdrAnalysis', group: 'menus', labelKey: 'settings.shortcuts.hdrAnalysis', defaults: ['Shift+h'] },
  { id: 'statsOverlay', group: 'menus', labelKey: 'settings.shortcuts.videoStats', defaults: ['Shift+i'] },
] as ShortcutAction[]).filter((a) => a.id !== 'onTop' || !isLinux()); // Wayland has no keep on top

const MOD_ORDER = ['Mod', 'Ctrl', 'Meta', 'Alt', 'Shift'];
const MOD_NAMES: Record<string, string> = { cmd: 'Mod', command: 'Mod', ctrl: 'Ctrl', control: 'Ctrl', alt: 'Alt', option: 'Alt', opt: 'Alt', shift: 'Shift', meta: 'Meta', win: 'Meta', mod: 'Mod' };

const KEY_ALIASES: Record<string, string> = {
  ' ': 'Space',
  spacebar: 'Space',
  space: 'Space',
  esc: 'Escape',
  escape: 'Escape',
  return: 'Enter',
  del: 'Delete',
  print: 'PrintScreen',
  prtsc: 'PrintScreen',
  printscreen: 'PrintScreen',
  pgup: 'PageUp',
  pgdn: 'PageDown',
  arrowup: 'ArrowUp',
  arrowdown: 'ArrowDown',
  arrowleft: 'ArrowLeft',
  arrowright: 'ArrowRight',
};

function normalizeKey(k: string): string {
  if (k.length === 1) return k.toLowerCase();
  const alias = KEY_ALIASES[k.toLowerCase()];
  if (alias) return alias;
  return k.length > 0 ? k[0].toUpperCase() + k.slice(1) : k;
}

/** Splits a spec into canonical modifiers and key. Returns null when empty. */
export function splitSpec(spec: string): { mods: string[]; key: string } | null {
  const s = spec.trim();
  if (!s) return null;
  let mods: string[] = [];
  let key: string;
  if (s === '+') {
    key = '+';
  } else if (s.endsWith('+')) {
    key = '+';
    mods = s.slice(0, -2).split('+');
  } else {
    const i = s.lastIndexOf('+');
    key = i >= 0 ? s.slice(i + 1) : s;
    mods = i >= 0 ? s.slice(0, i).split('+') : [];
  }
  const canon = new Set<string>();
  for (const m of mods) {
    const n = MOD_NAMES[m.trim().toLowerCase()];
    if (n) canon.add(n);
  }
  const ordered = MOD_ORDER.filter((m) => canon.has(m));
  const k = normalizeKey(key);
  if (!k) return null;
  return { mods: ordered, key: k };
}

/** The spec of a mouse button event (middle / side buttons), or null for left/right. */
export function mouseSpec(e: Pick<MouseEvent, 'button'>): 'MouseMiddle' | 'MouseBack' | 'MouseForward' | null {
  if (e.button === 1) return 'MouseMiddle';
  if (e.button === 3) return 'MouseBack';
  if (e.button === 4) return 'MouseForward';
  return null;
}

/** The spec of a wheel event (mouse wheel / trackpad scroll), or null for sideways/none. */
export function wheelSpec(e: Pick<WheelEvent, 'deltaY'>): 'WheelUp' | 'WheelDown' | null {
  if (e.deltaY < 0) return 'WheelUp';
  if (e.deltaY > 0) return 'WheelDown';
  return null;
}

/** Wheel delta normalized to pixels regardless of the event's deltaMode. */
export function wheelPixels(e: Pick<WheelEvent, 'deltaY' | 'deltaMode'>): number {
  if (e.deltaMode === 1) return e.deltaY * 40; // lines
  if (e.deltaMode === 2) return e.deltaY * 400; // pages
  return e.deltaY;
}

export function normalizeSpec(spec: string): string {
  const p = splitSpec(spec);
  if (!p) return '';
  return [...p.mods, p.key].join('+');
}

/** The spec of a keyboard event as it is stored, or null for a bare modifier. */
export function eventSpec(
  e: Pick<KeyboardEvent, 'key' | 'ctrlKey' | 'metaKey' | 'altKey' | 'shiftKey'> & { code?: string },
): string | null {
  const k = e.key;
  if (k === 'Shift' || k === 'Control' || k === 'Alt' || k === 'Meta' || k === 'AltGraph' || k === 'CapsLock' || k === 'OS') return null;
  // With Alt/Option held the browser reports a composed character ("˙" for
  // Option+H on macOS) or "Dead": recover the physical key from e.code.
  let altKey = '';
  if (e.altKey && e.code) {
    const key = /^Key([A-Z])$/.exec(e.code);
    const digit = /^Digit([0-9])$/.exec(e.code);
    if (key) altKey = key[1].toLowerCase();
    else if (digit) altKey = digit[1];
  }
  if (!altKey && (!k || k === 'Unidentified' || k === 'Dead' || k === 'Process')) return null;
  const mac = isMacOS();
  const mods: string[] = [];
  if (mac) {
    if (e.metaKey) mods.push('Mod');
    if (e.ctrlKey) mods.push('Ctrl');
  } else {
    if (e.ctrlKey) mods.push('Mod');
    if (e.metaKey) mods.push('Meta');
  }
  if (e.altKey) mods.push('Alt');
  let base: string;
  let shift = e.shiftKey;
  if (altKey) {
    base = altKey;
    if (/^[0-9]$/.test(base)) shift = false;
  } else if (k === ' ') base = 'Space';
  else if (k.length === 1) {
    base = k.toLowerCase();
    // Shifted symbols ('?', '}') already are the shifted character.
    if (!/[a-z0-9]/.test(base)) shift = false;
  } else base = k;
  if (shift) mods.push('Shift');
  return [...MOD_ORDER.filter((m) => mods.includes(m)), base].join('+');
}

/** Keys that never reach the player: the Mac's own menus take them first
 * (⌘W closes the player there), Windows keeps Alt F4 and the Win key. Linux
 * desktops do too, and take PrtSc for screenshots of their own. */
export function systemKey(spec: string): boolean {
  const n = normalizeSpec(spec);
  if (isLinux() && n.endsWith('PrintScreen')) return true;
  return isMacOS() ? /^Mod\+[acvxzqwh]$/.test(n) : n === 'Alt+F4' || n.includes('Meta+');
}

/** The keys an action answers to before or after the user's overrides. */
export function keysFor(overrides: Record<string, string[]> | undefined, action: Pick<ShortcutAction, 'id' | 'defaults'>): string[] {
  const o = overrides?.[action.id];
  const list = o !== undefined ? o : action.defaults.filter((k) => !systemKey(k));
  const seen = new Set<string>();
  const out: string[] = [];
  for (const spec of list) {
    const n = normalizeSpec(spec);
    if (n && !seen.has(n)) {
      seen.add(n);
      out.push(n);
    }
  }
  return out;
}

/** The action a key event drives, or undefined. */
export function actionForEvent(overrides: Record<string, string[]> | undefined, e: Pick<KeyboardEvent, 'key' | 'ctrlKey' | 'metaKey' | 'altKey' | 'shiftKey'> & { code?: string }): string | undefined {
  return actionForSpec(overrides, eventSpec(e));
}

export function actionForSpec(overrides: Record<string, string[]> | undefined, spec: string | null): string | undefined {
  if (!spec) return undefined;
  const n = normalizeSpec(spec);
  return PLAYER_ACTIONS.find((a) => keysFor(overrides, a).includes(n))?.id;
}

/** The overrides once `action` has `keys` (null: its defaults). A key belongs
 * to one action: `from` are those it was taken from. */
export function bindKeys(overrides: Record<string, string[]> | undefined, action: ShortcutAction, keys: string[] | null): { next: Record<string, string[]>; from: { action: ShortcutAction; key: string }[] } {
  const next = { ...overrides };
  if (keys) next[action.id] = keys;
  else delete next[action.id];
  const mine = keysFor(next, action);
  const from: { action: ShortcutAction; key: string }[] = [];
  for (const a of PLAYER_ACTIONS) {
    if (a.id === action.id) continue;
    const has = keysFor(next, a);
    const lost = has.filter((k) => mine.includes(k));
    if (!lost.length) continue;
    next[a.id] = has.filter((k) => !mine.includes(k));
    from.push(...lost.map((key) => ({ action: a, key })));
  }
  return { next, from };
}

const KEY_LABELS: Record<string, string> = {
  ArrowLeft: '←',
  ArrowRight: '→',
  ArrowUp: '↑',
  ArrowDown: '↓',
  Space: 'Space',
  Escape: 'Esc',
  PageUp: 'PgUp',
  PageDown: 'PgDn',
  Delete: 'Del',
  PrintScreen: 'PrtSc',
};
const MOUSE_LABELS = {
  WheelUp: 'settings.shortcuts.wheelUp',
  WheelDown: 'settings.shortcuts.wheelDown',
  MouseMiddle: 'settings.shortcuts.mouseMiddle',
  MouseBack: 'settings.shortcuts.mouseBack',
  MouseForward: 'settings.shortcuts.mouseForward',
} as const;

/** A spec as a keycap label: "⌘S", "⇧H" on macOS; "Ctrl S", "Shift H" elsewhere. */
export function formatSpec(spec: string): string {
  const p = splitSpec(spec);
  if (!p) return '';
  const mac = isMacOS();
  const mouse = MOUSE_LABELS[p.key as keyof typeof MOUSE_LABELS];
  const base = mouse ? t(mouse) : KEY_LABELS[p.key] ?? (p.key.length === 1 ? p.key.toUpperCase() : p.key);
  if (mac) {
    const glyph: Record<string, string> = { Mod: '⌘', Ctrl: '⌃', Alt: '⌥', Shift: '⇧', Meta: '⌘' };
    return p.mods.map((m) => glyph[m] ?? m).join('') + base;
  }
  const names: Record<string, string> = { Mod: 'Ctrl', Ctrl: 'Ctrl', Alt: 'Alt', Shift: 'Shift', Meta: isLinux() ? 'Super' : 'Win' };
  return [...p.mods.map((m) => names[m] ?? m), base].join(' ');
}

/** Whether the overrides differ from an action's defaults. */
export function isOverridden(overrides: Record<string, string[]> | undefined, action: Pick<ShortcutAction, 'id' | 'defaults'>): boolean {
  const o = overrides?.[action.id];
  if (o === undefined) return false;
  const a = keysFor(overrides, action).join('|');
  const b = keysFor(undefined, action).join('|');
  return a !== b;
}
/** The label of an action's first bound key (for tooltips), '' when unbound. */
export function primaryKbd(overrides: Record<string, string[]> | undefined, actionId: string): string {
  const a = PLAYER_ACTIONS.find((x) => x.id === actionId);
  if (!a) return '';
  const keys = keysFor(overrides, a);
  return keys.length ? formatSpec(keys[0]) : '';
}
