// Kubai icons -> custom SF Symbols (duotone and line) and Icons.generated.swift.
//   node ios/tools/icons/gen.mjs [folder of kubai-icons]
// The names are in names.json. The geometry (strokes to outlines, masks cut
// out) is done by outline.swift: a symbol may hold only filled paths.
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const app = path.join(here, '../../App');
const kubai = process.argv[2] ?? path.join(here, '../../../frontend/node_modules/kubai-icons');
const dist = path.join(kubai, 'dist');
const { lineIconMarkup } = await import(pathToFileURL(path.join(dist, 'runtime.js')));
const spec = JSON.parse(fs.readFileSync(path.join(here, 'names.json'), 'utf8'));

async function markup(name, style) {
  const file = path.join(dist, style, 'icons', `${name}.js`);
  if (!fs.existsSync(file)) return null;
  const d = (await import(pathToFileURL(file))).default;
  let m = (style === 'line' ? lineIconMarkup(d, { strokeWidth: 1.75 }) : d.markup).replace(/__K__/g, 'k');
  // The gauge's needle leans in Kubai's: on its disc the icon looked crooked.
  if (style === 'line') for (const [from, to] of spec.redraw[name] ?? []) { const was = m; m = m.replaceAll(new RegExp(from, 'g'), to); if (m === was) throw new Error(`redraw: ${name}`); }
  return `<svg viewBox="${d.viewBox}">${m}</svg>`;
}

const jobs = [], table = [], missing = [];
const add = async (name, get) => {
  const has = {};
  for (const style of ['duotone', 'line']) {
    const job = await get(style);
    if (job) { jobs.push({ name: `${name}.${style}`, ...job }); has[style] = true; }
  }
  if (!has.duotone && !has.line) return missing.push(name);
  table.push({ name, ...has });
};
for (const name of [...new Set(spec.icons.split(/\s+/))]) {
  await add(name, async (s) => { const svg = await markup(name, s); return svg && { svg }; });
}
for (const [name, c] of Object.entries(spec.compose)) {
  await add(name, async (s) => {
    const svg = await markup(c.base, s);
    const overlay = (await markup(c.overlay, s)) ?? (await markup(c.overlay, 'line'));
    return svg && overlay && { svg, overlay, x: c.x, y: c.y, size: c.size, cut: c.cut !== false };
  });
}
// The line icon, filled: for a glyph on a disc of its own.
const solid = spec.solid.split(' ');
for (const name of solid) jobs.push({ name: `${name}.solid`, svg: await markup(name, 'line'), solid: true });
// Drawn here, so that the outlined and the filled one are the same shape.
const box = (m) => `<svg viewBox="0 0 24 24">${m}</svg>`;
for (const [name, o] of Object.entries(spec.own)) {
  jobs.find((j) => j.name === `${name}.line`).svg = box(o.line);
  solid.push(name); jobs.push({ name: `${name}.solid`, svg: box(o.solid), minus: o.cut && box(o.cut) });
}
// Kubai's two-tone icon in one tone, its details cut out; the outlined one is
// its own edge, not Kubai's line icon, which is another drawing.
for (const name of spec.twoTone) {
  const svg = await markup(name, 'duotone');
  Object.assign(jobs.find((j) => j.name === `${name}.line`), { svg, edge: 1.75 / 24 });
  solid.push(name); jobs.push({ name: `${name}.solid`, svg, edge: 0 });
}
if (missing.length) console.warn('not in Kubai:', missing.join(' '));

const out = path.join(app, 'Resources/Assets.xcassets/Icons');
fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(out, { recursive: true });
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'mpg-icons-'));
fs.writeFileSync(path.join(tmp, 'jobs.json'), JSON.stringify(jobs));
execFileSync('swiftc', ['-O', path.join(here, 'outline.swift'), '-o', path.join(tmp, 'outline')], { stdio: 'inherit' });
execFileSync(path.join(tmp, 'outline'), [path.join(tmp, 'jobs.json'), out], { stdio: 'inherit' });
fs.rmSync(tmp, { recursive: true });

const reserved = new Set(['import', 'repeat', 'switch', 'case', 'default', 'func']);
const camel = (n) => n.replace(/-([a-z0-9])/g, (_, c) => c.toUpperCase());
const id = (n) => (reserved.has(camel(n)) ? `\`${camel(n)}\`` : camel(n));
table.sort((a, b) => (a.name < b.name ? -1 : 1));
const only = (style) => table.filter((t) => !t[style]).map((t) => `.${id(t.name)}`).join(', ');
fs.writeFileSync(path.join(app, 'Design/Icons.generated.swift'), `// Written by ios/tools/icons/gen.mjs from names.json. Don't edit.

nonisolated enum IconName: String, CaseIterable, Sendable {
${table.map((t) => `    case ${id(t.name)}${camel(t.name) === t.name ? '' : ` = "${t.name}"`}`).join('\n')}

    /// Drawn by Kubai as line icons only.
    static let lineOnly: Set<IconName> = [${only('duotone')}]
    /// Drawn by Kubai in two tones only.
    static let duotoneOnly: Set<IconName> = [${only('line')}]
    /// Also there as a filled glyph.
    static let solids: Set<IconName> = [${solid.map((n) => `.${id(n)}`).join(', ')}]
}
`);
console.log(`${table.length} icons, ${jobs.length} symbols`);
