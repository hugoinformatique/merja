/**
 * Langue de l'interface. Le cœur la décide : celle du système, ou celle choisie dans les réglages.
 * Les textes se lisent au chargement des modules : `main.tsx` règle la langue d'abord, et en changer recharge la page.
 */
export const LANGUAGES = ["fr", "en"] as const;
export type Spoken = (typeof LANGUAGES)[number];
export type Language = "system" | Spoken;

/** Chaque langue se nomme elle-même : on la reconnaît sans savoir lire celle affichée. */
export const NAMES: Record<Spoken, string> = { fr: "Français", en: "English" };

let current: Spoken = "fr";

export const spoken = (): Spoken => current;

export function speak(language: Spoken): void {
  current = language;
  document.documentElement.lang = language;
}

/**
 * Format des dates et des nombres. En anglais, celui du système s'il est anglais aussi : un Britannique
 * n'écrit pas ses dates comme un Américain.
 */
export function locale(): string {
  if (current === "fr") return "fr-FR";
  return navigator.languages.find((one) => one.split("-")[0] === current) ?? "en-US";
}

/** Horloge de 12 ou 24 heures, comme le système : un Allemand en anglais garde ses 24 heures. */
export function clock(): Intl.DateTimeFormatOptions {
  if (current === "fr") return {};
  const { hourCycle } = new Intl.DateTimeFormat(undefined, { hour: "numeric" }).resolvedOptions();
  return hourCycle ? { hourCycle } : {};
}
