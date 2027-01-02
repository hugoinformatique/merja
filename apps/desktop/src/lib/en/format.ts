/** Dates, durées et tailles. L'heure et le jour arrivent déjà écrits par `lib/format.ts`. */
export const format = {
  now: "just now",
  minutes: (count: number) => `${count} min`,
  hours: (count: number) => `${count} h`,
  yesterday: "yesterday",
  since: (duration: string) => `${duration} ago`,
  on: (day: string) => `on ${day}`,

  at: (hour: string) => `at ${hour}`,
  tomorrowAt: (hour: string) => `tomorrow at ${hour}`,
  yesterdayAt: (hour: string) => `yesterday at ${hour}`,
  dayAt: (day: string, hour: string) => `${day} at ${hour}`,
  /** En tête de ligne. */
  todayAt: (hour: string) => `Today at ${hour}`,

  /** Date déjà écrite par le système : l’anglais n’y retouche rien. */
  written: (date: string) => date,

  /** Un nom et ce qu’il vaut. La valeur peut manquer quand l’écran la met en forme lui-même. */
  labelled: (label: string, value = "") => `${label}: ${value}`,
  /** Entre deux mots que l’écran pose côte à côte. */
  comma: ", ",
  /** Plusieurs choses à la suite. Ce qui manque est passé. */
  list: (items: readonly (string | false | null | undefined)[]) => items.filter(Boolean).join(", "),
  percent: (value: number) => `${value}%`,
  bytes: (count: number) => `${count} B`,
  kilobytes: (count: number) => `${count} KB`,
  megabytes: (count: string) => `${count} MB`,
  gigabytes: (count: string) => `${count} GB`,

  /** « 8 s », « 1 min 12 s », « 2 h 05 min » : le second nombre a toujours deux chiffres. */
  seconds: (count: number) => `${count} s`,
  minutesSeconds: (minutes: number, seconds: string) => `${minutes} min ${seconds} s`,
  hoursMinutes: (hours: number, minutes: string) => `${hours} h ${minutes} min`,
};
