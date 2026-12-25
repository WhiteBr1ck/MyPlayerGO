import { chapterMarks, followsDrag } from '../../components/player/scrubMath';
import { closePage, dropPages, firstPage, forgetAccount, KEEP_PAGES, onForget, openPage, type Page } from '../pages';

/* The kept pages and the scrubber's sums: `node src/lib/test/run.mjs` (frontend/). */

let failures = 0;
let passes = 0;
function eq<T>(name: string, got: T, want: T) {
  const a = JSON.stringify(got);
  const b = JSON.stringify(want);
  if (a === b) passes++;
  else {
    failures++;
    console.log(`FAIL ${name}: got ${a}, want ${b}`);
  }
}
const navs = (p: Page[]) => p.map((x) => x.nav);

export function run(): number {
  // Opening and going back
  const home = firstPage('home');
  const two = openPage(home, 'server:a');
  eq('opens over', navs(two), ['home', 'server:a']);
  eq('keeps the page under it', two[0] === home[0], true);
  eq('the shown page again', openPage(two, 'server:a') === two, true);
  eq('back', closePage(two)[0] === home[0], true);
  eq('back at the first', closePage(home) === home, true);
  const again = openPage(two, 'home');
  eq('the same place anew is a page of its own', again[2].id !== again[0].id, true);
  let many = home;
  for (let i = 0; i < 9; i++) many = openPage(many, `server:${i}`);
  eq('keeps the last few', [many.length, many[many.length - 1].nav], [KEEP_PAGES, 'server:8']);

  // Something removed
  const gone = (n: string) => n === 'server:a';
  eq('removed while shown', navs(dropPages(two, gone, 'servers')), ['home', 'servers']);
  eq('removed underneath', navs(dropPages(openPage(two, 'settings'), gone, 'servers')), ['home', 'settings']);
  eq('nothing removed', dropPages(two, () => false, 'servers') === two, true);
  eq('the only page removed', navs(dropPages(firstPage('server:a'), gone, 'servers')), ['servers']);

  // Another account
  let kept = 1;
  onForget(() => (kept = 0));
  forgetAccount();
  eq('forgets', kept, 0);

  // Chapter marks
  eq('marks', chapterMarks([0, 600, 1200], 7200, 1000), [600, 1200]);
  eq('too close: the first stays', chapterMarks([600, 603, 606, 700], 7200, 1000), [600, 700]);
  eq('two at one time', chapterMarks([600, 600], 7200, 1000), [600]);
  eq('none at the ends', chapterMarks([10, 7190], 7200, 1000), []);
  eq('unknown length', chapterMarks([10], 0, 1000), []);

  // Following a drag
  eq('follows', followsDrag(100, 7200, true), true);
  eq('not into the end while playing', followsDrag(7197, 7200, true), false);
  eq('paused, to the end', followsDrag(7197, 7200, false), true);
  eq('a short clip', [followsDrag(8, 10, true), followsDrag(9.8, 10, true)], [true, false]);

  console.log(`${passes} passed, ${failures} failed`);
  return failures;
}
