import { locale } from "../language";

/** Accorde un nom : en anglais, seul 1 est au singulier. */
export function plural(count: number, one: string, many: string): string {
  return `${count.toLocaleString(locale())} ${count === 1 ? one : many}`;
}
