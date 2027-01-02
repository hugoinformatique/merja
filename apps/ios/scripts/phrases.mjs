#!/usr/bin/env node
// Compare les phrases du code Swift et leurs traductions, sans Xcode : manquantes, inutiles, valeurs oubliées, et
// phrases françaises restées hors de `tr(…)`. Une ligne française voulue finit par « // fr : raison ».
//   node apps/ios/scripts/phrases.mjs            contrôle
//   node apps/ios/scripts/phrases.mjs --missing  liste en JSON ce qui reste à traduire
import { readFileSync, readdirSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const ios = fileURLToPath(new URL("..", import.meta.url));
const resources = join(ios, "MerjaKit/Sources/MerjaKit/Resources");
// Une table par partie, pour qu'aucune ne devienne illisible.
const PARTS = {
  kit: ["MerjaKit/Sources"],
  views: ["App/Views"],
  app: ["App", "Island", "Notice", "Shared", "Watch"],
};
const FORMS = { en: ["one", "other"], ar: ["zero", "one", "two", "few", "many", "other"] };
const FRENCH =
  /[éèêàâçùûôîïœÉÈÀÇ«»’]|\b(le|la|les|un|une|des|du|est|sont|pas|pour|avec|dans|sur|votre|vos|cette|ce|et|ou|qui|que|aucune?|plus|sans|par|toutes?|tous|nouvelle|ouvrir|fermer|envoyer|annuler|choisir|serveur|compte|ajouter|retirer|modifier|lancer|jamais|toujours)\b/i;

const files = (dir) =>
  readdirSync(join(ios, dir), { recursive: true, withFileTypes: true })
    .filter((entry) => entry.isFile() && entry.name.endsWith(".swift"))
    .map((entry) => join(entry.parentPath, entry.name));

const escapes = { n: "\n", t: "\t", '"': '"', "\\": "\\", "'": "'", 0: "\0", r: "\r" };

/** Lit le littéral qui commence à `at`. Ses interpolations deviennent « %@ » ; leur code est relu à part. */
function literal(code, at) {
  const fence = code.startsWith('"""', at) ? '"""' : '"';
  let text = "";
  const inner = [];
  let i = at + fence.length;
  while (!code.startsWith(fence, i)) {
    if (i >= code.length || (fence === '"' && code[i] === "\n")) return null;
    if (code[i] !== "\\") {
      text += code[i++];
    } else if (code[i + 1] === "(") {
      const end = closing(code, i + 1);
      inner.push([i + 2, end]);
      text += "%@";
      i = end + 1;
    } else if (code[i + 1] === "u") {
      const [all, hex] = /^\\u\{([0-9a-fA-F]+)\}/.exec(code.slice(i, i + 12));
      text += String.fromCodePoint(Number.parseInt(hex, 16));
      i += all.length;
    } else {
      text += escapes[code[i + 1]] ?? (code[i + 1] === "\n" ? "" : code[i + 1]);
      i += 2;
    }
  }
  if (fence === '"""') {
    const lines = text.split("\n").slice(1);
    const margin = lines.pop().length;
    text = lines.map((line) => line.slice(margin)).join("\n");
  }
  return { text, inner, end: i + fence.length };
}

/** Saute un commentaire. Rend `at` si ce n'en est pas un. */
function comment(code, at) {
  if (code.startsWith("//", at)) return (code.indexOf("\n", at) + code.length + 1) % (code.length + 1) || code.length;
  if (code.startsWith("/*", at)) return code.indexOf("*/", at) + 2;
  return at;
}

/** Parenthèse qui ferme celle de `at`. */
function closing(code, at) {
  let depth = 0;
  for (let i = at; i < code.length; i++) {
    const after = comment(code, i);
    if (after !== i) i = after - 1;
    else if (code[i] === '"') i = literal(code, i).end - 1;
    else if (code[i] === "(") depth++;
    else if (code[i] === ")" && --depth === 0) return i;
  }
  throw new Error("parenthèse sans fin");
}

const normal = (text) => text.replaceAll("\u00a0", " ");

function scan(path) {
  const code = readFileSync(path, "utf8");
  const where = (at) => `${relative(ios, path)}:${code.slice(0, at).split("\n").length}`;
  const phrases = [];
  const plurals = [];
  const strays = [];
  const walk = (from, to, wrapped) => {
    for (let i = from; i < to; i++) {
      const after = comment(code, i);
      if (after !== i) {
        i = after - 1;
        continue;
      }
      const call = /^(tr|plural)\(/.exec(code.slice(i, i + 8));
      if (call && !/[\w]/.test(code[i - 1] ?? "") && !/func $/.test(code.slice(Math.max(0, i - 5), i))) {
        const open = i + call[1].length;
        const end = closing(code, open);
        const found = [];
        for (let j = open + 1; j < end; j++) {
          const past = comment(code, j);
          if (past !== j) j = past - 1;
          else if (code[j] === '"') {
            const one = literal(code, j);
            found.push({ text: normal(one.text), at: j, label: /(one|many|sense):\s*$/.exec(code.slice(open, j))?.[1] });
            for (const [a, b] of one.inner) walk(a, b, false);
            j = one.end - 1;
          }
        }
        const one = found.find(({ label }) => label === "one");
        const many = found.find(({ label }) => label === "many");
        if (call[1] === "plural" && found.length === 2) {
          plurals.push({ key: `%@ ${found[0].text}|%@ ${found[1].text}`, at: where(i) });
        } else if (one && many) {
          plurals.push({ key: `${one.text}|${many.text}`, at: where(i) });
        } else if (call[1] === "tr") {
          const sense = found.find(({ label }) => label === "sense");
          for (const one of found) {
            if (one !== sense) phrases.push({ key: one.text + (sense ? ` [${sense.text}]` : ""), at: where(one.at) });
          }
        }
        i = end;
      } else if (code[i] === '"') {
        const one = literal(code, i);
        if (!one) continue;
        const line = code.slice(i, code.indexOf("\n", one.end));
        if (!wrapped && FRENCH.test(one.text) && !/\/\/ fr : ./.test(line)) strays.push({ key: one.text, at: where(i) });
        for (const [a, b] of one.inner) walk(a, b, false);
        i = one.end - 1;
      }
    }
  };
  walk(0, code.length, false);
  return { phrases, plurals, strays };
}

const holes = (text) => (text.match(/%(\d+\$)?@/g) ?? []).length;
const problems = [];
const missing = {};
const known = {};
for (const [part, dirs] of Object.entries(PARTS)) {
  const mine = (path) => part === "views" || !path.startsWith(join(ios, "App/Views/"));
  const all = dirs.flatMap(files).filter(mine).map(scan);
  const phrases = new Map(all.flatMap((one) => one.phrases).map(({ key, at }) => [key, at]));
  const plurals = new Map(all.flatMap((one) => one.plurals).map(({ key, at }) => [key, at]));
  for (const { key, at } of all.flatMap((one) => one.strays)) problems.push(`${at} hors de tr(…) : ${key}`);

  for (const name of readdirSync(resources).filter((file) => file.endsWith(`.${part}.json`))) {
    const language = name.split(".")[0];
    const table = JSON.parse(readFileSync(join(resources, name), "utf8"));
    const lacks = (missing[name] = { phrases: [], plurals: [] });
    for (const [key, at] of phrases) {
      const said = table.phrases[key];
      if (!said) {
        lacks.phrases.push(key);
        problems.push(`${at} sans traduction (${language}) : ${key}`);
      } else if (holes(said) !== holes(key)) problems.push(`${name} : une valeur manque ou déborde : ${said}`);
    }
    for (const [key, at] of plurals) {
      const said = table.plurals[key];
      if (!said) lacks.plurals.push(key);
      if (!said || FORMS[language].some((form) => !said[form])) {
        problems.push(`${at} pluriel incomplet (${language}) : ${key}`);
      }
    }
    for (const [key, said] of Object.entries(table.phrases)) {
      const before = ((known[language] ??= {})[key] ??= said);
      if (before !== said) problems.push(`${name} : « ${key} » se dit aussi « ${before} » ailleurs`);
    }
    for (const key of Object.keys(table.phrases)) if (!phrases.has(key)) problems.push(`${name} : ne sert plus : ${key}`);
    for (const key of Object.keys(table.plurals)) if (!plurals.has(key)) problems.push(`${name} : ne sert plus : ${key}`);
  }
}

// Les réponses enregistrées de la démonstration sont en français : Demo/<langue>.table.json les traduit valeur par valeur.
const demo = join(ios, "Demo");
// « plus » est un abonnement ; un chemin ne se traduit pas.
const spoken = (text) => text !== "plus" && !/^\S+\/\S+$/.test(text) && (FRENCH.test(text) || / de | d'/.test(text));
const recorded = new Set();
const collect = (value) => {
  if (typeof value === "string") recorded.add(value);
  else if (value && typeof value === "object") Object.values(value).forEach(collect);
};
const demoFiles = readdirSync(demo).filter((file) => file.endsWith(".json"));
for (const name of demoFiles.filter((file) => !file.endsWith(".table.json"))) {
  collect(JSON.parse(readFileSync(join(demo, name), "utf8")));
}
for (const name of demoFiles.filter((file) => file.endsWith(".table.json"))) {
  const table = JSON.parse(readFileSync(join(demo, name), "utf8"));
  for (const text of recorded) {
    if (spoken(text) && !Object.hasOwn(table, text)) problems.push(`Demo/${name} sans traduction : ${JSON.stringify(text)}`);
  }
  for (const key of Object.keys(table)) if (!recorded.has(key)) problems.push(`Demo/${name} : ne sert plus : ${JSON.stringify(key)}`);
}

if (process.argv.includes("--missing")) console.log(JSON.stringify(missing, null, 2));
else {
  for (const problem of problems) console.log(problem);
  console.log(problems.length ? `${problems.length} à régler` : "Toutes les phrases sont traduites");
  process.exitCode = problems.length ? 1 : 0;
}
