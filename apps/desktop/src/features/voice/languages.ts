import { locale } from "@/lib/language";
export const LANGUAGES = ["fr", "en", "ar", "es", "de", "it", "pt", "nl"];

const names = new Intl.DisplayNames(locale(), { type: "language" });

export function languageName(code: string): string {
  const name = names.of(code) ?? code;
  return name.charAt(0).toUpperCase() + name.slice(1);
}
