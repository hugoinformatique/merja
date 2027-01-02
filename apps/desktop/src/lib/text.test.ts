import { afterEach, describe, expect, it, vi } from "vitest";
import { ar } from "./ar";
import { en } from "./en";
import { fr } from "./fr";
import { LANGUAGES, speak } from "./language";

type Node = Record<string, unknown>;

/** Toutes les entrées d'un catalogue, avec leur chemin : textes, fonctions et listes. */
function entries(value: unknown, path = ""): [string, unknown][] {
  if (typeof value !== "object" || value === null) return [[path, value]];
  return Object.entries(value as Node).flatMap(([key, item]) =>
    entries(item, path ? `${path}.${key}` : key),
  );
}

/** Ce que dit une fonction du catalogue, quelles que soient ses valeurs. */
function said(value: unknown, samples: unknown[] = [3, "x", ["x", "y"], true]): string {
  if (typeof value !== "function") return String(value);
  for (const sample of samples) {
    try {
      const args = Array.from({ length: value.length || 1 }, () => sample);
      const result: unknown = (value as (...args: unknown[]) => unknown)(...args);
      return typeof result === "string" ? result : JSON.stringify(result);
    } catch {
      // Cette fonction attend une autre sorte de valeur.
    }
  }
  return "";
}

afterEach(() => {
  speak("fr");
  vi.resetModules();
});

describe.each([
  ["en", en],
  ["ar", ar],
] as const)("catalogue %s", (_, catalogue) => {
  const french = new Map(entries(fr));
  const translated = new Map(entries(catalogue));

  // Le type l'exige déjà, sauf dans les listes ouvertes comme les échecs de l'agent.
  it("a les mêmes entrées que le français", () => {
    expect([...translated.keys()].sort()).toEqual([...french.keys()].sort());
  });

  it("ne laisse aucun texte vide", () => {
    const empty = (value: unknown) => typeof value === "string" && !value.trim();
    const wrong = [...translated].filter(
      ([path, value]) => empty(value) && !empty(french.get(path)),
    );
    expect(wrong.map(([path]) => path)).toEqual([]);
  });

  it("n’oublie aucune valeur", () => {
    const wrong = [...translated].filter(
      ([path, value]) =>
        typeof value === "function" && value.length !== (french.get(path) as () => void).length,
    );
    expect(wrong.map(([path]) => path)).toEqual([]);
  });

  it("ne garde pas de français", () => {
    const words =
      /[éèêàâçùûôîœ«»]|\b(le|les|une|des|est|sont|pas|pour|avec|dans|votre|vos|cette|qui|aucune?|sans)\b/i;
    const wrong = [...translated]
      .map(([path, value]) => `${path} : ${said(value)}`)
      .filter((line) => words.test(line.slice(line.indexOf(" : "))));
    expect(wrong).toEqual([]);
  });

  it("n’emploie ni tiret long, ni apostrophe droite", () => {
    const wrong = [...translated]
      .map(([path, value]) => `${path} : ${said(value)}`)
      .filter((line) => /[—–]|[a-z]'[a-z]/i.test(line));
    expect(wrong).toEqual([]);
  });
});

describe("catalogue ar", () => {
  it("ne garde pas d’anglais", () => {
    const words = /\b(the|and|your?|to|of|is|are|for|with|this|that|not|on|in|it|can|no)\b/i;
    const wrong = entries(ar)
      .map(([path, value]) => `${path} : ${said(value)}`)
      .filter((line) => words.test(line.slice(line.indexOf(" : "))));
    expect(wrong).toEqual([]);
  });

  // Sans isolement, « ~/projets/ » placé dans une phrase arabe s'affiche « /projets/~ ». Une heure ou une date
  // s'écrivent déjà dans la langue.
  it("isole les noms placés dans une phrase", () => {
    const sources = import.meta.glob<string>("./ar/*.ts", {
      query: "?raw",
      import: "default",
      eager: true,
    });
    const written =
      /^(at|average|date|day|duration|hour|minutes|rest|seconds|share|since|size|span|text|time|tokens|total|until|when|why)$/;
    const isolated = /\\u2068.*?\\u2069|isolated?\(`.*?`\)/g;
    const wrong = Object.entries(sources)
      .filter(([file]) => !/(format|plural)\.ts$/.test(file))
      .flatMap(([file, source]) =>
        [...source.matchAll(/(\w+)\??: string\b/g)]
          .map(([, one]) => one!)
          .filter(
            (one) => !written.test(one) && source.replace(isolated, "").includes(`\${${one}}`),
          )
          .map((one) => `${file} ${one}`),
      );
    expect([...new Set(wrong)]).toEqual([]);
  });

  it("emploie la ponctuation arabe", () => {
    const wrong = entries(ar)
      .map(([path, value]) => `${path} : ${said(value)}`)
      .filter((line) => /[\u0600-\u06ff)»\u2069]\s*[,;?]/.test(line));
    expect(wrong).toEqual([]);
  });
});

it("sert le catalogue de la langue réglée avant son chargement", async () => {
  for (const language of LANGUAGES) {
    vi.resetModules();
    const fresh = await import("./language");
    fresh.speak(language);
    const { t } = await import("./text");
    expect(t.common.cancel).toBe({ fr: "Annuler", en: "Cancel", ar: "إلغاء" }[language]);
    expect(document.documentElement.lang).toBe(language);
    expect(document.documentElement.dir).toBe(language === "ar" ? "rtl" : "ltr");
  }
});
