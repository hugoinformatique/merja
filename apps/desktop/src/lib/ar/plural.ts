import { locale } from "../language";

/** Les formes d'un nom : « جلسة واحدة », « جلستان », puis derrière le nombre « جلسات » (3), « جلسة » (11), « جلسة » (100). */
type Forms = readonly [one: string, two: string, few: string, many: string, other: string];

const rules = new Intl.PluralRules("ar");

/** Accorde un nom. Un et deux se disent sans chiffre : leur forme est entière. */
export function plural(count: number, [one, two, few, many, other]: Forms): string {
  const form = rules.select(count);
  if (form === "one") return one;
  if (form === "two") return two;
  const noun = form === "few" ? few : form === "many" ? many : other;
  return `${count.toLocaleString(locale())} ${noun}`;
}

/** Un nom, un chemin ou une commande dans une phrase : sa ponctuation reste de son côté. */
export const name = (text: string) => `\u2068${text}\u2069`;
