import { chapterMarks, followsDrag } from '../../components/player/scrubMath';
import type { PluginInfo } from '../../types/app';
import { accentInUse, LOOK_VARS, lookVars, pluginText, themeInUse } from '../pluginLook';
import { closePage, dropPages, firstPage, forgetAccount, KEEP_PAGES, onForget, openPage, type Page } from '../pages';

/* The kept pages, the scrubber's sums and the plugins' themes: `node src/lib/test/run.mjs` (frontend/). */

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

  // A plugin's texts (as Go chooses them, plugin_test.go)
  const text = { 'zh-TW': '繁', 'en-US': 'en', fr: 'fr' };
  eq('texts', ['zh-CN', 'zh-TW', 'en-US'].map((l) => pluginText(text, l)), ['繁', '繁', 'en']);
  eq('any text', [pluginText({ ja: 'b', fr: 'a' }, 'zh-CN'), pluginText({ '': 'x' }, 'en-US'), pluginText({}, 'zh-CN'), pluginText(undefined, 'zh-CN')], ['a', 'x', '', '']);

  // Its themes
  const moss = { id: 'a.b/moss', name: { '': 'Moss' }, light: { accent: '#2f7d4f', window: '#e3eae1', raised: '#fcfefb' }, dark: {} };
  const pack = { id: 'a.b', enabled: true, broken: '', themes: [moss] } as unknown as PluginInfo;
  const set = { themePack: 'a.b/moss', accent: 'blue' };
  eq('in use', themeInUse(set, [pack])?.id, 'a.b/moss');
  eq('switched off, broken, gone, none', [themeInUse(set, [{ ...pack, enabled: false }]), themeInUse(set, [{ ...pack, broken: 'x' }]), themeInUse(set, []), themeInUse({}, [pack])].every((x) => x === undefined), true);
  eq('accents', [accentInUse(set, [pack], 'light'), accentInUse(set, [pack], 'dark'), accentInUse({ ...set, themeAccentOff: true }, [pack], 'light'), accentInUse({ accent: '' }, [pack], 'light')], ['#2f7d4f', 'blue', 'blue', 'graphite']);
  const vars = lookVars(moss.light, 'light');
  eq('only what it gives', [vars['--bg-window'], vars['--bg-raised'], vars['--bg-canvas'], vars['--bg-sunken'], vars['--field-bg-focus']], ['#e3eae1', '#fcfefb', undefined, undefined, '#fcfefb']);
  eq('nothing for the other appearance', [lookVars(moss.dark, 'dark'), lookVars(undefined, 'light')], [{}, {}]);
  eq('only known variables', Object.keys(vars).every((k) => (LOOK_VARS as readonly string[]).includes(k)), true);

  console.log(`${passes} passed, ${failures} failed`);
  return failures;
}
