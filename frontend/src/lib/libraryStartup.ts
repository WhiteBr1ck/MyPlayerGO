import type { LibraryScanStatus, LocalLibrary } from '../types/app';

export const IDLE_SCAN_DELAY_MS = 3000;
export const IDLE_SCAN_MAX_WAIT_MS = 10000;

export interface StartupSchedulerClock {
  now(): number;
  setTimeout(fn: () => void, ms: number): number;
  clearTimeout(id: number): void;
  /** Runs fn after the first screen frame has painted; returns a cancel function. */
  afterFirstPaint?(fn: () => void): () => void;
  /** Runs fn during browser idle time with a timeout; returns a cancel function. */
  requestIdle?(fn: () => void, timeoutMs: number): () => void;
}

export interface LibraryStartupCallbacks {
  fetchStatuses: () => Promise<LibraryScanStatus[]>;
  onStatuses?: (statuses: LibraryScanStatus[]) => void;
  /** Immediate cold-start initialization for unindexed non-manual libraries. */
  initLibrary: (libraryId: string) => Promise<void> | void;
  /** Deferred auto-scan trigger for already-indexed due libraries. */
  scanDue: () => Promise<void> | void;
}

export interface LibraryStartupOptions {
  delayMs?: number;
  maxWaitMs?: number;
}

export interface LibraryDueState {
  unindexed: boolean;
  due: boolean;
}

/** Evaluates a library's scan policy against its last status and current time. */
export function evaluateLibraryDue(
  lib: LocalLibrary,
  status: LibraryScanStatus | undefined,
  nowMs: number,
): LibraryDueState {
  if (!lib.folders?.length) return { unindexed: false, due: false };
  if (status?.running) return { unindexed: false, due: false };
  const policy = lib.scan?.rescan ?? '';
  const last = status?.lastScanned ?? 0;
  if (last <= 0) {
    const unindexed = policy !== 'manual';
    return { unindexed, due: unindexed };
  }
  switch (policy) {
    case 'manual':
      return { unindexed: false, due: false };
    case '12h':
      return { unindexed: false, due: nowMs - last >= 12 * 3600_000 };
    case '24h':
      return { unindexed: false, due: nowMs - last >= 24 * 3600_000 };
    default: // '' | 'start'
      return { unindexed: false, due: true };
  }
}

export function createBrowserStartupClock(): StartupSchedulerClock {
  return {
    now: () => Date.now(),
    setTimeout: (fn, ms) => window.setTimeout(fn, ms),
    clearTimeout: (id) => window.clearTimeout(id),
    afterFirstPaint: (fn) => {
      if (typeof window === 'undefined' || typeof window.requestAnimationFrame !== 'function') {
        const id = setTimeout(fn, 0);
        return () => clearTimeout(id);
      }
      let f1 = 0;
      let f2 = 0;
      let canceled = false;
      f1 = window.requestAnimationFrame(() => {
        if (canceled) return;
        f2 = window.requestAnimationFrame(() => {
          if (!canceled) fn();
        });
      });
      return () => {
        canceled = true;
        if (f1) window.cancelAnimationFrame(f1);
        if (f2) window.cancelAnimationFrame(f2);
      };
    },
    requestIdle: (fn, timeoutMs) => {
      const w = typeof window !== 'undefined' ? (window as Window & {
        requestIdleCallback?: (cb: () => void, opts?: { timeout: number }) => number;
        cancelIdleCallback?: (id: number) => void;
      }) : undefined;
      if (w?.requestIdleCallback) {
        const id = w.requestIdleCallback(() => fn(), { timeout: Math.max(0, timeoutMs) });
        return () => w.cancelIdleCallback?.(id);
      }
      const id = window.setTimeout(fn, 0);
      return () => window.clearTimeout(id);
    },
  };
}

export interface LibraryStartupCoordinator {
  /** Starts startup coordination for the active account's visible local libraries. */
  start(accountId: string, libs: LocalLibrary[]): Promise<void>;
  /** Records a manual scan, cancel, or save so deferred auto-scan will not override it. */
  markManualAction(libraryId: string): void;
  /** Records library deletion so pending timers never re-trigger a deleted library. */
  onLibraryDeleted(libraryId: string): void;
  /** Cancels all pending timers and advances session generation (used on account switch). */
  reset(nextAccountId?: string): void;
  /** Permanently cancels all timers and drops in-flight completions on unmount. */
  dispose(): void;
}

/**
 * Coordinates local media library startup with first-screen priority:
 * - Zero libraries -> zero local-library RPCs.
 * - Unindexed non-manual libraries -> immediate cold-start initialization.
 * - Already-indexed due libraries -> deferred until ~3s idle after first paint
 *   (with a ~10s maxWait fallback), deduplicated by (accountId, library set, gen).
 * - Manual scan/cancel/save/delete and account switch cancel stale timers cleanly.
 */
export function createLibraryStartupCoordinator(
  callbacks: LibraryStartupCallbacks,
  clock: StartupSchedulerClock = createBrowserStartupClock(),
  options: LibraryStartupOptions = {},
): LibraryStartupCoordinator {
  const delayMs = options.delayMs ?? IDLE_SCAN_DELAY_MS;
  const maxWaitMs = Math.max(delayMs, options.maxWaitMs ?? IDLE_SCAN_MAX_WAIT_MS);

  let gen = 0;
  let disposed = false;
  let accountId = '';
  let activeSessionKey = '';
  let currentLibs: LocalLibrary[] = [];
  let suppressed = new Set<string>();
  let pendingDueIds = new Set<string>();
  let scheduledDeferred = false;
  let firedDeferred = false;

  let cancelPaint: (() => void) | null = null;
  let delayTimer: number | null = null;
  let maxWaitTimer: number | null = null;
  let cancelIdle: (() => void) | null = null;

  const clearTimers = () => {
    if (cancelPaint) {
      cancelPaint();
      cancelPaint = null;
    }
    if (delayTimer !== null) {
      clock.clearTimeout(delayTimer);
      delayTimer = null;
    }
    if (maxWaitTimer !== null) {
      clock.clearTimeout(maxWaitTimer);
      maxWaitTimer = null;
    }
    if (cancelIdle) {
      cancelIdle();
      cancelIdle = null;
    }
    scheduledDeferred = false;
  };

  const reset = (nextAccountId = '') => {
    gen++;
    clearTimers();
    accountId = nextAccountId;
    activeSessionKey = '';
    currentLibs = [];
    suppressed = new Set<string>();
    pendingDueIds = new Set<string>();
    firedDeferred = false;
  };

  const markManualAction = (libraryId: string) => {
    if (!libraryId) return;
    suppressed.add(libraryId);
    pendingDueIds.delete(libraryId);
    if (scheduledDeferred && pendingDueIds.size === 0) {
      clearTimers();
    }
  };

  const onLibraryDeleted = (libraryId: string) => {
    currentLibs = currentLibs.filter((l) => l.id !== libraryId);
    markManualAction(libraryId);
  };

  const start = async (nextAccountId: string, libs: LocalLibrary[]): Promise<void> => {
    if (disposed) return;
    if (nextAccountId !== accountId) {
      reset(nextAccountId);
    }
    if (!libs.length) {
      clearTimers();
      currentLibs = [];
      activeSessionKey = `${nextAccountId}|empty`;
      return;
    }

    const sig = `${nextAccountId}|${libs
      .map((l) => `${l.id}:${l.scan?.rescan ?? ''}:${l.folders?.length ?? 0}`)
      .sort()
      .join(',')}`;
    if (sig === activeSessionKey) {
      return;
    }
    activeSessionKey = sig;
    currentLibs = libs.slice();
    const myGen = gen;

    let statuses: LibraryScanStatus[];
    try {
      statuses = await callbacks.fetchStatuses();
    } catch {
      if (myGen === gen && !disposed) {
        activeSessionKey = '';
      }
      return;
    }
    if (myGen !== gen || disposed) return;

    if (Array.isArray(statuses)) {
      callbacks.onStatuses?.(statuses);
    }
    const byId = new Map((Array.isArray(statuses) ? statuses : []).map((s) => [s.libraryId, s]));
    const nowMs = clock.now();

    const coldIds: string[] = [];
    const dueIds: string[] = [];
    for (const lib of currentLibs) {
      if (suppressed.has(lib.id)) continue;
      const evalRes = evaluateLibraryDue(lib, byId.get(lib.id), nowMs);
      if (evalRes.unindexed) coldIds.push(lib.id);
      else if (evalRes.due) dueIds.push(lib.id);
    }

    // Immediate cold-start initialization for unindexed non-manual libraries.
    for (const id of coldIds) {
      if (myGen !== gen || disposed) return;
      suppressed.add(id);
      void Promise.resolve(callbacks.initLibrary(id)).catch(() => {});
    }

    // Defer auto-scan of already-indexed due libraries until idle after first paint.
    if (dueIds.length === 0 || firedDeferred || scheduledDeferred) return;
    pendingDueIds = new Set(dueIds);
    scheduledDeferred = true;

    const fireIfStillNeeded = () => {
      clearTimers();
      if (myGen !== gen || disposed || firedDeferred) return;
      const liveIds = new Set(currentLibs.map((l) => l.id));
      let hasEligible = false;
      for (const id of pendingDueIds) {
        if (liveIds.has(id) && !suppressed.has(id)) {
          hasEligible = true;
          break;
        }
      }
      pendingDueIds.clear();
      firedDeferred = true;
      if (!hasEligible) return;
      void Promise.resolve(callbacks.scanDue()).catch(() => {});
    };

    const armTimers = () => {
      if (myGen !== gen || disposed || firedDeferred || !scheduledDeferred) return;
      maxWaitTimer = clock.setTimeout(fireIfStillNeeded, maxWaitMs);
      delayTimer = clock.setTimeout(() => {
        delayTimer = null;
        if (myGen !== gen || disposed || firedDeferred) return;
        if (clock.requestIdle) {
          cancelIdle = clock.requestIdle(fireIfStillNeeded, Math.max(0, maxWaitMs - delayMs));
        } else {
          fireIfStillNeeded();
        }
      }, delayMs);
    };

    if (clock.afterFirstPaint) {
      cancelPaint = clock.afterFirstPaint(() => {
        cancelPaint = null;
        armTimers();
      });
    } else {
      armTimers();
    }
  };

  const dispose = () => {
    disposed = true;
    reset();
  };

  return { start, markManualAction, onLibraryDeleted, reset, dispose };
}
