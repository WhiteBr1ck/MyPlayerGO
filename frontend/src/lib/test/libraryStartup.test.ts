import {
  createLibraryStartupCoordinator,
  evaluateLibraryDue,
  IDLE_SCAN_DELAY_MS,
  IDLE_SCAN_MAX_WAIT_MS,
  type StartupSchedulerClock,
} from '../libraryStartup';
import type { LibraryScanStatus, LocalLibrary } from '../../types/app';

interface FakeTimer {
  id: number;
  at: number;
  fn: () => void;
  canceled: boolean;
}

function createFakeClock(startMs = 1_700_000_000_000, opts: { idleYields?: boolean } = {}) {
  let now = startMs;
  let nextId = 1;
  const timers: FakeTimer[] = [];
  const paintQueue: { fn: () => void; canceled: boolean }[] = [];
  const idleQueue: { fn: () => void; canceled: boolean }[] = [];
  const idleYields = opts.idleYields ?? true;

  const clock: StartupSchedulerClock = {
    now: () => now,
    setTimeout: (fn, ms) => {
      const id = nextId++;
      timers.push({ id, at: now + Math.max(0, ms), fn, canceled: false });
      return id;
    },
    clearTimeout: (id) => {
      for (const t of timers) {
        if (t.id === id) t.canceled = true;
      }
    },
    afterFirstPaint: (fn) => {
      const entry = { fn, canceled: false };
      paintQueue.push(entry);
      return () => {
        entry.canceled = true;
      };
    },
    requestIdle: (fn) => {
      const entry = { fn, canceled: false };
      idleQueue.push(entry);
      return () => {
        entry.canceled = true;
      };
    },
  };

  const flushMicrotasks = async () => {
    for (let i = 0; i < 6; i++) await Promise.resolve();
  };

  const emitFirstPaint = async (deltaMs = 16) => {
    now += deltaMs;
    const batch = paintQueue.splice(0, paintQueue.length);
    for (const p of batch) {
      if (!p.canceled) p.fn();
    }
    await flushMicrotasks();
  };

  const flushIdle = async () => {
    if (!idleYields) return;
    const batch = idleQueue.splice(0, idleQueue.length);
    for (const item of batch) {
      if (!item.canceled) item.fn();
    }
    await flushMicrotasks();
  };

  const advanceBy = async (ms: number) => {
    const target = now + ms;
    while (true) {
      let next: FakeTimer | null = null;
      for (const t of timers) {
        if (!t.canceled && t.at <= target && (!next || t.at < next.at || (t.at === next.at && t.id < next.id))) {
          next = t;
        }
      }
      if (!next) break;
      next.canceled = true;
      now = next.at;
      next.fn();
      await flushMicrotasks();
      await flushIdle();
    }
    now = target;
    await flushIdle();
  };

  return {
    clock,
    elapsed: () => now - startMs,
    now: () => now,
    emitFirstPaint,
    advanceBy,
    flushMicrotasks,
  };
}

function makeLib(id: string, rescan: '' | 'start' | '12h' | '24h' | 'manual' = 'start', folders = ['/media/' + id]): LocalLibrary {
  return {
    id,
    name: id,
    type: 'movie',
    folders,
    pinned: true,
    showOnHome: true,
    scan: { rescan },
    scrape: { mode: 'local_only' },
    createdAt: 1,
  };
}

function makeStatus(libraryId: string, lastScanned: number, running = false): LibraryScanStatus {
  return {
    libraryId,
    running,
    phase: running ? 'walking' : lastScanned > 0 ? 'done' : '',
    scannedDirs: 0,
    scannedFiles: 0,
    totalItems: lastScanned > 0 ? 100 : 0,
    unitCount: lastScanned > 0 ? 100 : 0,
    added: 0,
    removed: 0,
    lastScanned,
  };
}

export async function runLibraryStartupTests(): Promise<number> {
  let failures = 0;
  let passes = 0;
  const eq = <T>(name: string, got: T, want: T) => {
    const a = JSON.stringify(got);
    const b = JSON.stringify(want);
    if (a === b) passes++;
    else {
      failures++;
      console.log(`FAIL ${name}: got ${a}, want ${b}`);
    }
  };

  // 1. Zero libraries -> zero local-library RPC calls.
  {
    const fk = createFakeClock();
    let statusCalls = 0;
    let initCalls = 0;
    let scanDueCalls = 0;
    const coord = createLibraryStartupCoordinator(
      {
        fetchStatuses: async () => {
          statusCalls++;
          return [];
        },
        initLibrary: () => {
          initCalls++;
        },
        scanDue: () => {
          scanDueCalls++;
        },
      },
      fk.clock,
    );
    await coord.start('acct-empty', []);
    await fk.emitFirstPaint(16);
    await fk.advanceBy(20_000);
    eq('zero-libs: fetchStatuses skipped', statusCalls, 0);
    eq('zero-libs: initLibrary skipped', initCalls, 0);
    eq('zero-libs: scanDue skipped', scanDueCalls, 0);
    coord.dispose();
  }

  // 2. Cached index -> first screen renders immediately (t=0ms); auto-scan waits ~3s idle after paint.
  {
    const fk = createFakeClock();
    const firstScreenReadyAt = fk.elapsed();
    let firstAutoScanAt = -1;
    let scanDueCalls = 0;
    let initCalls = 0;
    const lib = makeLib('lib-cached', 'start');
    const coord = createLibraryStartupCoordinator(
      {
        fetchStatuses: async () => [makeStatus('lib-cached', fk.now() - 60_000)],
        initLibrary: () => {
          initCalls++;
        },
        scanDue: () => {
          scanDueCalls++;
          if (firstAutoScanAt < 0) firstAutoScanAt = fk.elapsed();
        },
      },
      fk.clock,
    );
    await coord.start('acct-1', [lib]);
    await fk.emitFirstPaint(16);
    await fk.advanceBy(IDLE_SCAN_DELAY_MS - 1);
    eq('cached-idle: no auto-scan before 3s delay', scanDueCalls, 0);
    await fk.advanceBy(1);
    eq('cached-idle: auto-scan triggers at 3s idle', scanDueCalls, 1);
    eq('cached-idle: initLibrary not called for cached lib', initCalls, 0);
    eq('cached-idle: relative delay matches paint + 3000ms', firstAutoScanAt - firstScreenReadyAt, 16 + IDLE_SCAN_DELAY_MS);
    console.log(
      `[metric] cached-idle: firstScreenReady=${firstScreenReadyAt}ms, firstPaint=16ms, firstAutoScanStart=${firstAutoScanAt}ms (delta=+${firstAutoScanAt - firstScreenReadyAt}ms)`,
    );
    coord.dispose();
  }

  // 3. Cached index under busy main thread (idle never yields) -> 10s maxWait fallback triggers.
  {
    const fk = createFakeClock(1_700_000_000_000, { idleYields: false });
    let firstAutoScanAt = -1;
    let scanDueCalls = 0;
    const lib = makeLib('lib-busy', 'start');
    const coord = createLibraryStartupCoordinator(
      {
        fetchStatuses: async () => [makeStatus('lib-busy', fk.now() - 60_000)],
        initLibrary: () => {},
        scanDue: () => {
          scanDueCalls++;
          if (firstAutoScanAt < 0) firstAutoScanAt = fk.elapsed();
        },
      },
      fk.clock,
    );
    await coord.start('acct-1', [lib]);
    await fk.emitFirstPaint(20);
    await fk.advanceBy(IDLE_SCAN_MAX_WAIT_MS - 1);
    eq('cached-busy: waiting for 10s fallback', scanDueCalls, 0);
    await fk.advanceBy(1);
    eq('cached-busy: 10s maxWait fallback fires', scanDueCalls, 1);
    eq('cached-busy: fallback timing', firstAutoScanAt, 20 + IDLE_SCAN_MAX_WAIT_MS);
    console.log(`[metric] cached-busy-fallback: firstScreenReady=0ms, firstPaint=20ms, firstAutoScanStart=${firstAutoScanAt}ms`);
    coord.dispose();
  }

  // 4. Rescan policy evaluation (manual, 12h, 24h, start) & cold-start immediate response.
  {
    const now = 1_700_000_000_000;
    eq('policy manual unindexed -> not due', evaluateLibraryDue(makeLib('m0', 'manual'), makeStatus('m0', 0), now), { unindexed: false, due: false });
    eq('policy manual indexed -> not due', evaluateLibraryDue(makeLib('m1', 'manual'), makeStatus('m1', now - 48 * 3600_000), now), { unindexed: false, due: false });
    eq('policy 12h fresh -> not due', evaluateLibraryDue(makeLib('h12a', '12h'), makeStatus('h12a', now - 6 * 3600_000), now), { unindexed: false, due: false });
    eq('policy 12h stale -> due', evaluateLibraryDue(makeLib('h12b', '12h'), makeStatus('h12b', now - 13 * 3600_000), now), { unindexed: false, due: true });
    eq('policy 24h fresh -> not due', evaluateLibraryDue(makeLib('h24a', '24h'), makeStatus('h24a', now - 20 * 3600_000), now), { unindexed: false, due: false });
    eq('policy 24h stale -> due', evaluateLibraryDue(makeLib('h24b', '24h'), makeStatus('h24b', now - 25 * 3600_000), now), { unindexed: false, due: true });

    const fk = createFakeClock(now);
    const inited: { id: string; at: number }[] = [];
    let scanDueCalls = 0;
    const coldStartLib = makeLib('lib-cold', 'start');
    const coldManualLib = makeLib('lib-manual', 'manual');
    const coord = createLibraryStartupCoordinator(
      {
        fetchStatuses: async () => [makeStatus('lib-cold', 0), makeStatus('lib-manual', 0)],
        initLibrary: (id) => {
          inited.push({ id, at: fk.elapsed() });
        },
        scanDue: () => {
          scanDueCalls++;
        },
      },
      fk.clock,
    );
    await coord.start('acct-cold', [coldStartLib, coldManualLib]);
    eq('cold-start: non-manual unindexed starts immediately at 0ms', inited, [{ id: 'lib-cold', at: 0 }]);
    await fk.emitFirstPaint(16);
    await fk.advanceBy(15_000);
    eq('cold-start: no redundant deferred scanDue', scanDueCalls, 0);
    console.log(`[metric] cold-start: firstScreenReady=0ms, coldInitStart=${inited[0]?.at ?? -1}ms`);
    coord.dispose();
  }

  // 5. Manual priority (scan / cancel / delete) suppresses deferred timer.
  {
    const fk = createFakeClock();
    let scanDueCalls = 0;
    const lib = makeLib('lib-man', 'start');
    const coord = createLibraryStartupCoordinator(
      {
        fetchStatuses: async () => [makeStatus('lib-man', fk.now() - 60_000)],
        initLibrary: () => {},
        scanDue: () => {
          scanDueCalls++;
        },
      },
      fk.clock,
    );
    await coord.start('acct-1', [lib]);
    await fk.emitFirstPaint(16);
    await fk.advanceBy(1000);
    coord.markManualAction('lib-man');
    await fk.advanceBy(15_000);
    eq('manual-priority: canceled/manual lib not re-launched by old timer', scanDueCalls, 0);
    coord.dispose();
  }

  // 6. Delete suppresses deferred timer.
  {
    const fk = createFakeClock();
    let scanDueCalls = 0;
    const lib = makeLib('lib-del', 'start');
    const coord = createLibraryStartupCoordinator(
      {
        fetchStatuses: async () => [makeStatus('lib-del', fk.now() - 60_000)],
        initLibrary: () => {},
        scanDue: () => {
          scanDueCalls++;
        },
      },
      fk.clock,
    );
    await coord.start('acct-1', [lib]);
    await fk.emitFirstPaint(16);
    await fk.advanceBy(500);
    coord.onLibraryDeleted('lib-del');
    await fk.advanceBy(15_000);
    eq('delete-library: deleted lib not launched by old timer', scanDueCalls, 0);
    coord.dispose();
  }

  // 7. Duplicate start() calls are deduplicated by (accountId, library signature, gen).
  {
    const fk = createFakeClock();
    let statusCalls = 0;
    let scanDueCalls = 0;
    const lib = makeLib('lib-dup', 'start');
    const coord = createLibraryStartupCoordinator(
      {
        fetchStatuses: async () => {
          statusCalls++;
          return [makeStatus('lib-dup', fk.now() - 60_000)];
        },
        initLibrary: () => {},
        scanDue: () => {
          scanDueCalls++;
        },
      },
      fk.clock,
    );
    await Promise.all([coord.start('acct-1', [lib]), coord.start('acct-1', [lib])]);
    await coord.start('acct-1', [lib]);
    await fk.emitFirstPaint(16);
    await fk.advanceBy(15_000);
    eq('dedupe: fetchStatuses called once', statusCalls, 1);
    eq('dedupe: scanDue called once', scanDueCalls, 1);
    coord.dispose();
  }

  // 8. Account switch cancels pending timers AND drops stale in-flight status response.
  {
    const fk = createFakeClock();
    let resolveAcctA!: (v: LibraryScanStatus[]) => void;
    const receivedStatuses: string[][] = [];
    let scanDueCalls = 0;
    const coord = createLibraryStartupCoordinator(
      {
        fetchStatuses: () =>
          new Promise<LibraryScanStatus[]>((resolve) => {
            resolveAcctA = resolve;
          }),
        onStatuses: (st) => {
          receivedStatuses.push(st.map((s) => s.libraryId));
        },
        initLibrary: () => {},
        scanDue: () => {
          scanDueCalls++;
        },
      },
      fk.clock,
    );
    const pA = coord.start('acct-A', [makeLib('lib-A', 'start')]);
    // Switch to Account B (zero libraries) BEFORE Account A's status RPC resolves.
    coord.reset('acct-B');
    await coord.start('acct-B', []);
    resolveAcctA([makeStatus('lib-A', fk.now() - 60_000)]);
    await pA;
    await fk.emitFirstPaint(16);
    await fk.advanceBy(15_000);
    eq('account-switch-inflight: stale status dropped', receivedStatuses, []);
    eq('account-switch-inflight: stale timer never fires', scanDueCalls, 0);

    // Now test switching AFTER timer is armed in Account B -> switch to Account C cancels timer.
    let statusCalls2 = 0;
    const coord2 = createLibraryStartupCoordinator(
      {
        fetchStatuses: async () => {
          statusCalls2++;
          return [makeStatus('lib-B', fk.now() - 60_000)];
        },
        initLibrary: () => {},
        scanDue: () => {
          scanDueCalls++;
        },
      },
      fk.clock,
    );
    await coord2.start('acct-B', [makeLib('lib-B', 'start')]);
    await fk.emitFirstPaint(16);
    await fk.advanceBy(1500);
    coord2.reset('acct-C');
    await coord2.start('acct-C', []);
    await fk.advanceBy(15_000);
    eq('account-switch-armed: fetched once for B', statusCalls2, 1);
    eq('account-switch-armed: B timer canceled on switch to C', scanDueCalls, 0);
    coord.dispose();
    coord2.dispose();
  }

  console.log(`libraryStartup: ${passes} passed, ${failures} failed`);
  return failures;
}
