// Writes App/Resources/Strings/desktop.json: every text of the desktop app
// as {"key": ["中文", "English"]}, so both versions say the same.
//   node ios/tools/gen-strings.mjs
import { writeFileSync } from 'node:fs';
import { zhCN } from '../../frontend/src/i18n/zh-CN.ts';
import { enUS } from '../../frontend/src/i18n/en-US.ts';

const out = {};
function walk(zh, en, path) {
  for (const [k, v] of Object.entries(zh)) {
    const key = path ? `${path}.${k}` : k;
    if (typeof v === 'string') out[key] = [v, en?.[k] ?? v];
    else if (Array.isArray(v)) v.forEach((s, i) => { if (typeof s === 'string') out[`${key}.${i}`] = [s, en?.[k]?.[i] ?? s]; });
    else if (v && typeof v === 'object') walk(v, en?.[k], key);
  }
}
walk(zhCN, enUS, '');
writeFileSync(new URL('../App/Resources/Strings/desktop.json', import.meta.url), JSON.stringify(out, null, 0).replaceAll('],"', '],\n"') + '\n');
console.log(Object.keys(out).length, 'strings');
