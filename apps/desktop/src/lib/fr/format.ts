/** Dates, durées et tailles. L'heure et le jour arrivent déjà écrits par `lib/format.ts`. */
export const format = {
  now: "à l’instant",
  minutes: (count: number) => `${count} min`,
  hours: (count: number) => `${count} h`,
  yesterday: "hier",

  at: (hour: string) => `à ${hour}`,
  tomorrowAt: (hour: string) => `demain à ${hour}`,
  yesterdayAt: (hour: string) => `hier à ${hour}`,
  dayAt: (day: string, hour: string) => `${day} à ${hour}`,
  /** En tête de ligne. */
  todayAt: (hour: string) => `Aujourd’hui à ${hour}`,

  percent: (value: number) => `${value} %`,
  bytes: (count: number) => `${count} o`,
  kilobytes: (count: number) => `${count} Ko`,
  megabytes: (count: string) => `${count} Mo`,
  gigabytes: (count: string) => `${count} Go`,

  /** « 8 s », « 1 min 12 », « 2 h 05 » : le second nombre a toujours deux chiffres. */
  seconds: (count: number) => `${count} s`,
  minutesSeconds: (minutes: number, seconds: string) => `${minutes} min ${seconds}`,
  hoursMinutes: (hours: number, minutes: string) => `${hours} h ${minutes}`,
};
