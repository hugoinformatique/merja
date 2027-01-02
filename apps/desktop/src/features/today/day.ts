import { dated, isoDay } from "@/features/routines/rhythm";
import { opening } from "@/lib/format";

/** Midi : un changement d'heure ne fait pas sauter de jour. */
const noon = (day: string) => new Date(`${day}T12:00`);

export function shift(day: string, step: number): string {
  const date = noon(day);
  date.setDate(date.getDate() + step);
  return isoDay(date.getTime());
}

/** « Samedi 26 décembre », avec l'année quand ce n'est pas celle en cours. */
export function dayTitle(day: string, now = Date.now()): string {
  return opening(dated(noon(day).getTime(), now, { weekday: "long" }));
}
