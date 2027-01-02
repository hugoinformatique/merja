import { afterEach, describe, expect, it, vi } from "vitest";

const WINDOWS =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0";
const MAC =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)";

/** Recharge les modules comme si la page s'ouvrait sur ce système. */
function open(agent: string) {
  vi.resetModules();
  vi.spyOn(navigator, "userAgent", "get").mockReturnValue(agent);
}

/** Tous les textes fixes d'un catalogue, avec leur chemin. */
function texts(value: unknown, path = ""): [string, string][] {
  if (typeof value === "string") return [[path, value]];
  if (typeof value !== "object" || value === null) return [];
  return Object.entries(value).flatMap(([key, item]) => texts(item, path ? `${path}.${key}` : key));
}

afterEach(() => {
  vi.restoreAllMocks();
  vi.resetModules();
});

describe("textes selon l'ordinateur", () => {
  it("ne parle jamais du Mac à qui utilise Windows", async () => {
    open(WINDOWS);
    const { fr } = await import("./fr");
    const { en } = await import("./en");
    for (const catalogue of [fr, en]) {
      const wrong = texts(catalogue).filter(([, text]) =>
        /\bMac\b|Trousseau|barre de menus|Réglages Système|Keychain|menu bar|System Settings|⌘/i.test(
          text,
        ),
      );
      // Ceux-là parlent d'un Mac qui servirait de serveur, quel que soit l'ordinateur devant soi.
      expect(wrong.map(([path]) => path).sort()).toEqual([
        "setup.machine.macLater",
        "setup.machine.macLaterBody",
      ]);
    }
  });

  it("garde les mots du Mac sur un Mac", async () => {
    open(MAC);
    const { fr } = await import("./fr");
    const { en } = await import("./en");
    for (const [catalogue, keychain] of [
      [fr, "Trousseau"],
      [en, "Keychain"],
    ] as const) {
      const all = texts(catalogue).map(([, text]) => text);
      expect(all.some((text) => text.includes(keychain))).toBe(true);
      expect(
        all.filter((text) =>
          /\b(ce|this|votre|your) PC\b|Windows|Gestionnaire d’identification|Credential Manager/.test(
            text,
          ),
        ),
      ).toEqual([]);
    }
  });
});

describe("raccourcis affichés", () => {
  it("annonce Ctrl+Maj sur Windows, comme les touches à presser", async () => {
    open(WINDOWS);
    const { keys } = await import("@/ui");
    expect(keys("mod+b")).toBe("Ctrl+Maj+B");
    expect(keys("mod+enter")).toBe("Ctrl+Entrée");
    expect(keys("esc")).toBe("Échap");
  });

  it("garde ⌘ sur un Mac", async () => {
    open(MAC);
    const { keys } = await import("@/ui");
    expect(keys("mod+b")).toBe("⌘B");
    expect(keys("mod+shift+f")).toBe("⌘⇧F");
  });
});
