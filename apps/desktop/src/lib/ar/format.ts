import { plural } from "./plural";

/** Dates, durées et tailles. L'heure et le jour arrivent déjà écrits par `lib/format.ts`. */
export const format = {
  now: "الآن",
  minutes: (count: number) => `${count} د`,
  hours: (count: number) => `${count} س`,
  yesterday: "أمس",
  since: (duration: string) => `منذ ${duration}`,
  on: (day: string) => `في ${day}`,

  at: (hour: string) => `الساعة ${hour}`,
  tomorrowAt: (hour: string) => `غدًا الساعة ${hour}`,
  yesterdayAt: (hour: string) => `أمس الساعة ${hour}`,
  dayAt: (day: string, hour: string) => `${day} الساعة ${hour}`,
  /** En tête de ligne. */
  todayAt: (hour: string) => `اليوم الساعة ${hour}`,

  /** Date déjà écrite par le système : l’arabe n’y retouche rien. */
  written: (date: string) => date,

  /** Un nom et ce qu’il vaut. La valeur peut manquer quand l’écran la met en forme lui-même. */
  labelled: (label: string, value = "") => `${label}: ${value}`,
  /** Entre deux mots que l’écran pose côte à côte. */
  comma: "، ",
  /** Plusieurs choses à la suite. Ce qui manque est passé. */
  list: (items: readonly (string | false | null | undefined)[]) => items.filter(Boolean).join("، "),
  percent: (value: number) => `${value}%`,
  bytes: (count: number) => plural(count, ["بايت واحد", "2 بايت", "بايت", "بايت", "بايت"]),
  kilobytes: (count: number) => `${count} ك.ب`,
  megabytes: (count: string) => `${count} م.ب`,
  gigabytes: (count: string) => `${count} غ.ب`,

  /** « 8 ث », « 1 د 12 ث », « 2 س 05 د » : le second nombre a toujours deux chiffres. */
  seconds: (count: number) => `${count} ث`,
  minutesSeconds: (minutes: number, seconds: string) => `${minutes} د ${seconds} ث`,
  hoursMinutes: (hours: number, minutes: string) => `${hours} س ${minutes} د`,
};
