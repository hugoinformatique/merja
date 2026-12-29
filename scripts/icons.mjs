// Dessine le logo et les icônes du Mac, de l'iPhone et de la montre à partir d'une seule forme.
// Usage : . scripts/env.sh && node scripts/icons.mjs (demande npm ci dans apps/desktop et le Chromium de Playwright)
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const desktop = join(root, "apps/desktop");
const mac = join(desktop, "src-tauri/icons");
const phone = join(root, "apps/ios/App/Resources/Assets.xcassets/AppIcon.appiconset");
const watch = join(root, "apps/ios/Watch/Resources/Assets.xcassets/AppIcon.appiconset");

/** Deux gouttes qui fusionnent, dans un carré de 200. Le contour est celui d'un flou suivi d'un seuil, réécrit en courbes. */
const DROPS =
  "M131.72 116.55C122.51 124.06 122.75 137.34 107.36 148.78C96.83 156.62 83.44 159.56 70.58 156.87C57.75 154.17 46.68 146.11 40.18 134.72C33.70 123.35 32.38 109.75 36.56 97.35C40.75 84.93 50.06 74.90 62.13 69.78C79.48 62.43 90.56 69.19 101.74 64.06C111.50 59.59 117.90 48.16 134.95 48.68C145.86 49.01 155.81 54.99 161.21 64.47C166.62 73.95 166.71 85.56 161.45 95.12C153.29 109.93 140.05 109.76 131.72 116.55Z";
/** Le milieu à l'œil, entre le centre de gravité et celui du cercle qui entoure la forme. */
const MIDDLE = [99, 101.5];

/** Jusqu'à 32 pixels, la forme se lit comme une pilule : les gouttes s'écartent et le col s'affine. Même formule que `glyph.rs`. */
const LARGE = { x: 73, y: 121, radius: 41 };
const SMALL = { x: 141, y: 71, radius: 29 };
const NECK = 33;
const SMALL_MIDDLE = [101, 102];

/** Contour de cette forme : pour chaque point de l'axe qui relie les gouttes, sa largeur de part et d'autre. */
function apart() {
  const length = Math.hypot(SMALL.x - LARGE.x, SMALL.y - LARGE.y);
  const [ux, uy] = [(SMALL.x - LARGE.x) / length, (SMALL.y - LARGE.y) / length];
  const distance = (along, aside) => {
    const large = Math.hypot(along, aside) - LARGE.radius;
    const small = Math.hypot(along - length, aside) - SMALL.radius;
    const near = Math.max(NECK - Math.abs(large - small), 0) / NECK;
    return Math.min(large, small) - (near * near * NECK) / 4;
  };
  const width = (along) => {
    let [inside, outside] = [0, 100];
    for (let step = 0; step < 30; step += 1) {
      const middle = (inside + outside) / 2;
      if (distance(along, middle) < 0) inside = middle;
      else outside = middle;
    }
    return inside;
  };
  const [from, to] = [-LARGE.radius, length + SMALL.radius];
  const steps = Array.from({ length: 181 }, (_, step) => from + ((to - from) * (1 - Math.cos((step / 180) * Math.PI))) / 2);
  const side = (sign) => steps.map((along) => [LARGE.x + ux * along - uy * sign * width(along), LARGE.y + uy * along + ux * sign * width(along)]);
  const points = [...side(1), ...side(-1).reverse()];
  return `M${points.map(([x, y]) => `${x.toFixed(2)} ${y.toFixed(2)}`).join("L")}Z`;
}

const stops = (colors) => colors.map((color, index) => `<stop offset="${index}" stop-color="${color}" />`).join("");

const inks = ([from, to], shine) => `<linearGradient id="eau" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="200" y2="200">${stops([from, to])}</linearGradient>
    <radialGradient id="reflet" gradientUnits="userSpaceOnUse" cx="70" cy="60" r="100"><stop offset="0" stop-color="#fff" stop-opacity="${shine}" /><stop offset="1" stop-color="#fff" stop-opacity="0" /></radialGradient>`;

const paint = (shape) => `<path fill="url(#eau)" d="${shape}" />
  <path fill="url(#reflet)" d="${shape}" />`;
const drops = paint(DROPS);

const BLUE = ["#7DD3FC", "#2563EB"];
const SHINE = 0.55;

/** Le logo seul, sans fond. */
const logo = `<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="27 30 144 144">
  <defs>
    ${inks(BLUE, SHINE)}
  </defs>
  ${drops}
</svg>
`;

/** Le logo en symbole d'iOS, pour les places où le système n'accepte que cela : centre de contrôle, écran verrouillé, onglets.
 *  Repères du modèle d'Apple, dans les trois tailles : la ligne de base, et le haut des capitales 70 plus haut. */
const symbol = () => {
  const left = 260;
  const sizes = [
    ["S", 146, 0.63],
    ["M", 346, 0.8],
    ["L", 546, 1.02],
  ];
  const line = (id, at) => `    <path id="${id}" d="M18,${at} l764,0" />`;
  const margin = (id, at, base) => `    <path id="${id}" d="M${at.toFixed(2)},${base - 90} l0,104" />`;
  const guides = sizes.flatMap(([size, base, scale]) => [
    line(`Capline-${size}`, base - 70),
    line(`Baseline-${size}`, base),
    margin(`left-margin-Regular-${size}`, left - 6, base),
    margin(`right-margin-Regular-${size}`, left + 132 * scale + 6, base),
  ]);
  const glyphs = sizes.map(([size, base, scale]) => {
    const shape = moved(DROPS, ([x, y]) => [left + (x - 33.2) * scale, base - 35 + (y - 103.5) * scale]);
    return `    <g id="Regular-${size}"><path d="${shape}" /></g>`;
  });
  return `<?xml version="1.0" encoding="UTF-8"?>
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="800" height="600">
  <g id="Notes" font-family="sans-serif" font-size="13">
    <text id="template-version" x="785" y="575" text-anchor="end">Template v.3.0</text>
  </g>
  <g id="Guides" stroke="rgb(39,170,225)" stroke-width="0.5">
${guides.join("\n")}
  </g>
  <g id="Symbols">
${glyphs.join("\n")}
  </g>
</svg>
`;
};

/** Le même contour, chaque point déplacé : un symbole ne garde pas les transformations. */
function moved(shape, move) {
  return shape.replace(/(-?[\d.]+) (-?[\d.]+)/g, (_, x, y) => move([Number(x), Number(y)]).map((value) => value.toFixed(2)).join(" "));
}

/** La forme au milieu d'une icône de 1024, `scale` fois plus grande. */
const centered = (scale, [x, y] = MIDDLE, shape = drops) =>
  `<g transform="translate(${512 - x * scale} ${512 - y * scale}) scale(${scale})">
  ${shape}
  </g>`;

/** Le Mac affiche l'icône telle quelle : le carré arrondi, sa marge et son ombre en font partie. */
const tile = (shape, shine = SHINE) => `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    ${inks(BLUE, shine)}
    <filter id="ombre" x="-10%" y="-10%" width="120%" height="125%">
      <feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#0b131b" flood-opacity="0.32" />
    </filter>
  </defs>
  <rect x="100" y="100" width="824" height="824" rx="186" fill="#fff" filter="url(#ombre)" />
  ${shape}
</svg>
`;

/** Windows n'ajoute ni marge ni ombre, et ses icônes touchent presque le bord : les nôtres aussi. */
const plate = (shape, shine = SHINE) => `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>${inks(BLUE, shine)}</defs>
  <rect x="24" y="24" width="976" height="976" rx="212" fill="#fff" />
  ${shape}
</svg>
`;

/** L'iPhone et la montre découpent eux-mêmes l'icône : elle remplit le carré, sans transparence. */
const full = (paper, ink = BLUE, shine = SHINE) => `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    ${inks(ink, shine)}
    <linearGradient id="fond" x1="0" y1="0" x2="0" y2="1">${stops(paper)}</linearGradient>
  </defs>
  <rect width="1024" height="1024" fill="url(#fond)" />
  ${centered(5)}
</svg>`;

writeFileSync(join(root, "docs/images/logo.svg"), logo);
writeFileSync(join(root, "apps/ios/Shared/Marks.xcassets/merja.drops.symbolset/merja.svg"), symbol());
writeFileSync(join(mac, "icon.svg"), tile(centered(4)));

/** Images d'un `.icns` : un nom de quatre lettres, une longueur en-tête compris, puis les données. */
function images(file) {
  const data = readFileSync(file);
  const found = new Map();
  for (let at = 8; at < data.length; at += data.readUInt32BE(at + 4))
    found.set(data.toString("latin1", at, at + 4), data.subarray(at, at + data.readUInt32BE(at + 4)));
  return found;
}

/** Images d'un `.ico`, par largeur : une fiche de 16 octets chacune, qui dit où sont ses données. */
function layers(file) {
  const data = readFileSync(file);
  const found = new Map();
  for (let index = 0; index < data.readUInt16LE(4); index += 1) {
    const card = data.subarray(6 + 16 * index, 22 + 16 * index);
    const start = card.readUInt32LE(12);
    found.set(card[0] || 256, { card: Buffer.from(card), body: data.subarray(start, start + card.readUInt32LE(8)) });
  }
  return found;
}

/** Un `.ico` : la petite forme du logo jusqu'à 32 pixels, la grande au-delà. */
function ico(big, little) {
  const kept = [...layers(big)].map(([size, layer]) => (size <= 32 ? layers(little).get(size) : layer));
  let at = 6 + 16 * kept.length;
  for (const { card, body } of kept) {
    card.writeUInt32LE(at, 12);
    at += body.length;
  }
  const head = Buffer.from([0, 0, 1, 0, kept.length, 0]);
  return Buffer.concat([head, ...kept.map(({ card }) => card), ...kept.map(({ body }) => body)]);
}

/** 16 points à un et deux pixels par point, puis 32 points, avec les masques des anciens formats. */
const LITTLE = ["is32", "s8mk", "ic11", "il32", "l8mk"];

const folder = mkdtempSync(join(tmpdir(), "icones-"));
try {
  const make = (source, output) =>
    execFileSync(join(desktop, "node_modules/.bin/tauri"), ["icon", source, "--output", output], { cwd: desktop, stdio: "ignore" });
  const [big, little] = [join(folder, "grande"), join(folder, "petite")];
  make(join(mac, "icon.svg"), big);
  writeFileSync(join(folder, "petite.svg"), tile(centered(4.6, SMALL_MIDDLE, paint(apart())), 0.2));
  make(join(folder, "petite.svg"), little);
  for (const name of ["128x128.png", "128x128@2x.png"]) copyFileSync(join(big, name), join(mac, name));
  copyFileSync(join(little, "32x32.png"), join(mac, "32x32.png"));

  const all = images(join(big, "icon.icns"));
  const small = images(join(little, "icon.icns"));
  for (const name of LITTLE) {
    if (!all.has(name) || !small.has(name)) throw new Error(`${name} manque dans l'icône du Mac`);
    all.set(name, small.get(name));
  }
  const body = Buffer.concat([...all.values()]);
  const head = Buffer.from("icns\0\0\0\0", "latin1");
  head.writeUInt32BE(body.length + head.length, 4);
  writeFileSync(join(mac, "icon.icns"), Buffer.concat([head, body]));

  const windows = [join(folder, "windows-grande"), join(folder, "windows-petite")];
  writeFileSync(`${windows[0]}.svg`, plate(centered(4.8)));
  writeFileSync(`${windows[1]}.svg`, plate(centered(5.6, SMALL_MIDDLE, paint(apart())), 0.2));
  for (const base of windows) make(`${base}.svg`, base);
  writeFileSync(join(mac, "icon.ico"), ico(...windows.map((base) => join(base, "icon.ico"))));
} finally {
  rmSync(folder, { recursive: true });
}

const { chromium } = createRequire(join(desktop, "package.json"))("@playwright/test");
const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 1024, height: 1024 } });
  const white = full(["#fff", "#fff"]);
  for (const [path, image] of [
    [join(phone, "icon.png"), white],
    [join(watch, "icon.png"), white],
    // Les deux autres apparences d'iOS : un fond sombre, et des gris que le système teinte.
    [join(phone, "icon-dark.png"), full(["#1b2733", "#0d141b"])],
    [join(phone, "icon-tinted.png"), full(["#1a1a1a", "#000"], ["#e6e6e6", "#8c8c8c"])],
  ]) {
    await page.setContent(`<style>body{margin:0}svg{display:block}</style>${image}`);
    await page.screenshot({ path });
  }
} finally {
  await browser.close();
}
