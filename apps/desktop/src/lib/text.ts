import { ar } from "./ar";
import { en } from "./en";
import { fr } from "./fr";
import { spoken } from "./language";

/** Le français décide des entrées ; une phrase précise y devient « une phrase », pour qu'on puisse la traduire. */
type Translated<T> = T extends string
  ? string
  : T extends (...args: infer Args) => infer Result
    ? (...args: Args) => Translated<Result>
    : T extends object
      ? { readonly [Key in keyof T]: Translated<T[Key]> }
      : T;

/** Forme de tout catalogue : une traduction doit fournir les mêmes entrées. */
export type Catalogue = Translated<typeof fr>;

/** Textes de l'interface, dans la langue réglée avant le chargement de ce module. */
export const t: Catalogue = { fr, en, ar }[spoken()];
