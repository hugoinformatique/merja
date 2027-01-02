/**
 * Notes de version : celles livrées avec l'app (releases/notes.json) et celles que le manifeste de mise à
 * jour annonce. Le choix des versions à montrer est le même que sur l'iPhone.
 */
import { spoken } from "@/lib/language";
import bundled from "../../../../../releases/notes.json";

export type Kind = "new" | "better" | "fixed" | "security";
export type Platform = "mac" | "iphone";

export interface Item {
  kind: Kind;
  on: Platform[];
  title: string;
  body: string;
  open?: string | undefined;
}

export interface Release {
  version: string;
  date: string;
  title: string;
  items: Item[];
}

/** L'anglais d'une version, au même rang que ses éléments. Absent des annonces faites avant la 1.4. */
interface English {
  title: string;
  items: Pick<Item, "title" | "body">[];
}

/** La version dans la langue affichée. Une langue sans notes lit l'anglais. */
const translated = (release: Release, en: English): Release =>
  spoken() === "fr"
    ? release
    : {
        ...release,
        title: en.title,
        items: release.items.map((item, at) => ({ ...item, ...en.items[at] })),
      };

/** La plus récente d'abord. Le fichier est vérifié par `scripts/notes.mjs check`. */
export const RELEASES = (bundled as (Release & { en: English })[]).map(({ en, ...release }) =>
  translated(release, en),
);

const numbers = (version: string) =>
  /^\d+\.\d+\.\d+$/.test(version) ? version.split(".").map(Number) : undefined;

/** `false` aussi quand l'un des deux numéros est illisible. */
export function isOlder(version: string, than: string): boolean {
  const a = numbers(version);
  const b = numbers(than);
  if (!a || !b) return false;
  const at = a.findIndex((part, index) => part !== b[index]);
  return at >= 0 && a[at]! < b[at]!;
}

export interface News {
  latest: Release;
  /** Versions sautées, montrées repliées sous la dernière. */
  skipped: Release[];
}

/**
 * Ce qu'il y a à montrer au lancement. Sans mémoire, un serveur déjà configuré dit que l'app servait
 * avant : sinon c'est une première installation, et rien ne s'ouvre.
 */
export function unseen(
  current: string,
  seen: string | null | undefined,
  configured: boolean,
  releases: Release[] = RELEASES,
): News | undefined {
  const latest = releases.find((release) => release.version === current);
  if (!latest) return undefined;
  if (seen == null) return configured ? { latest, skipped: [] } : undefined;
  if (!isOlder(seen, current)) return undefined;
  const skipped = releases.filter(
    ({ version }) => isOlder(seen, version) && isOlder(version, current),
  );
  return { latest, skipped };
}

/** La version installée et les précédentes, pour qui veut les relire. */
export function installed(current: string, releases: Release[] = RELEASES): News {
  const latest = releases.find(({ version }) => !isOlder(current, version)) ?? releases[0]!;
  return { latest, skipped: [] };
}

export const older = (version: string, releases: Release[] = RELEASES) =>
  releases.filter((release) => isOlder(release.version, version));

// Le manifeste vient du réseau : tout ce qui sort de la forme attendue l'écarte en entier.

const KINDS: readonly unknown[] = ["new", "better", "fixed", "security"];
const PLATFORMS: readonly unknown[] = ["mac", "iphone"];
const LONGEST = 20_000;

/** Texte seul, borné, sans caractère de commande ni sens d'écriture forcé. */
const line = (value: unknown, max: number): value is string =>
  typeof value === "string" &&
  value.trim().length > 0 &&
  value.length <= max &&
  !/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(value);

const record = (value: unknown): value is Record<string, unknown> =>
  typeof value === "object" && value !== null && !Array.isArray(value);

function item(value: unknown): Item | undefined {
  if (!record(value)) return undefined;
  const { kind, on, title, body } = value;
  if (!KINDS.includes(kind) || !line(title, 60) || !line(body, 160)) return undefined;
  if (!Array.isArray(on) || !on.length || on.length > 2) return undefined;
  if (!on.every((one) => PLATFORMS.includes(one))) return undefined;
  // `open` est laissé de côté : l'écran d'une version pas encore installée n'existe pas.
  return { kind: kind as Kind, on: on as Platform[], title, body };
}

/** L'anglais annoncé, s'il répond exactement au français. */
function english(value: unknown, count: number): English | undefined {
  if (!record(value) || !line(value.title, 100) || !Array.isArray(value.items)) return undefined;
  const items = value.items.filter(
    (one): one is English["items"][number] =>
      record(one) && line(one.title, 60) && line(one.body, 160),
  );
  return items.length === count && items.length === value.items.length
    ? { title: value.title, items: items.map(({ title, body }) => ({ title, body })) }
    : undefined;
}

/** Notes de `version` annoncées par le manifeste, `null` si elles ne sont pas exactement lisibles. */
export function announced(notes: string | null | undefined, version: string): Release | null {
  if (!notes || notes.length > LONGEST) return null;
  let value: unknown;
  try {
    value = JSON.parse(notes);
  } catch {
    return null;
  }
  if (!record(value) || value.version !== version || !numbers(version)) return null;
  const { date, title, items } = value;
  if (typeof date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(date)) return null;
  if (Number.isNaN(Date.parse(date)) || !line(title, 100)) return null;
  if (!Array.isArray(items) || !items.length || items.length > 30) return null;
  const read = items.map(item);
  if (read.includes(undefined)) return null;
  const release = { version, date, title, items: read as Item[] };
  const en = english(value.en, read.length);
  return en ? translated(release, en) : release;
}
