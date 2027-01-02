// Runs the tests of the kept pages, the scrubber and the plugins' themes with plain Node (no test runner in this
// project): `node src/lib/test/run.mjs` from frontend/. Node strips
// the TypeScript types; this hook resolves extensionless relative imports
// ("./cjk") to their .ts files the way Vite does.
import { register } from 'node:module';

register(
  'data:text/javascript,' +
    encodeURIComponent(`
export async function resolve(spec, ctx, next) {
  if ((spec.startsWith('./') || spec.startsWith('../')) && !/\\.[a-z]+$/i.test(spec)) {
    try { return await next(spec + '.ts', ctx); } catch {}
  }
  return next(spec, ctx);
}`),
);

const { run } = await import('./ui.test.ts');
const { runLibraryStartupTests } = await import('./libraryStartup.test.ts');
const failed = run() + (await runLibraryStartupTests());
process.exitCode = failed ? 1 : 0;
