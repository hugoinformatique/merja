import { clock, locale } from "./language";
import { t } from "./text";

const text = t.format;
const LOCALE = locale();
const time = new Intl.DateTimeFormat(LOCALE, { hour: "2-digit", minute: "2-digit", ...clock() });
const day = new Intl.DateTimeFormat(LOCALE, { day: "numeric", month: "short" });
const weekday = new Intl.DateTimeFormat(LOCALE, { weekday: "long" });
const compact = new Intl.NumberFormat(LOCALE, { notation: "compact", maximumFractionDigits: 1 });
const DAY = 86_400_000;

function midnight(at: number): number {
  return new Date(at).setHours(0, 0, 0, 0);
}

/** « à l’instant », « 12 min », « 3 h », « hier », « 4 déc. ». */
export function ago(at: number, now = Date.now()): string {
  const minutes = Math.floor((now - at) / 60_000);
  if (minutes < 1) return text.now;
  if (minutes < 60) return text.minutes(minutes);
  const days = Math.round((midnight(now) - midnight(at)) / DAY);
  if (days === 0) return text.hours(Math.floor(minutes / 60));
  return days === 1 ? text.yesterday : day.format(at);
}

/** Le même moment dans une phrase : « à l’instant », « il y a 12 min », « hier », « le 4 déc. ». */
export function since(at: number, now = Date.now()): string {
  const minutes = Math.floor((now - at) / 60_000);
  const said = ago(at, now);
  if (minutes < 1) return said;
  const days = Math.round((midnight(now) - midnight(at)) / DAY);
  if (minutes < 60 || days === 0) return text.since(said);
  return days === 1 ? said : text.on(said);
}

/** « 23 déc. » */
export const date = (at: number): string => day.format(at);

const price = new Intl.NumberFormat(LOCALE, { style: "currency", currency: "EUR" });
export const euros = (cents: number): string => price.format(cents / 100);

/** « à 18:40 », « demain à 09:00 », « jeudi à 09:00 », « 4 janv. à 09:00 ». */
export function when(at: number, now = Date.now()): string {
  const days = Math.round((midnight(at) - midnight(now)) / DAY);
  const hour = time.format(at);
  if (days === 0) return text.at(hour);
  if (days === 1) return text.tomorrowAt(hour);
  if (days > 1 && days < 7) return text.dayAt(weekday.format(at), hour);
  if (days === -1) return text.yesterdayAt(hour);
  return text.dayAt(day.format(at), hour);
}

/** Le même moment en tête de ligne : « Aujourd’hui à 18:40 », « Hier à 09:12 ». */
export function moment(at: number, now = Date.now()): string {
  return midnight(at) === midnight(now) ? text.todayAt(time.format(at)) : opening(when(at, now));
}

/** Avec une majuscule, pour ouvrir une ligne. */
export const opening = (text: string): string => text.charAt(0).toUpperCase() + text.slice(1);

export function count(value: number): string {
  return compact.format(value);
}

export function percent(value: number): string {
  return text.percent(Math.round(value));
}

/** Taille d'un fichier. */
export function weight(bytes: number): string {
  if (bytes < 1024) return text.bytes(bytes);
  if (bytes < 1_048_576) return text.kilobytes(Math.round(bytes / 1024));
  const size = bytes / 1_048_576;
  return text.megabytes(size.toLocaleString(LOCALE, { maximumFractionDigits: 1 }));
}

/** Arrondit vers le bas pour ne jamais annoncer plus que ce qui reste. */
export function gigabytes(bytes: number): string {
  const size = Math.floor((bytes / 1_073_741_824) * 10) / 10;
  return text.gigabytes(size.toLocaleString(LOCALE));
}

/** Raccourcit le dossier personnel en `~`. */
export function tilde(path: string, home: string | undefined): string {
  return home && (path === home || path.startsWith(`${home}/`))
    ? `~${path.slice(home.length)}`
    : path;
}

/** « 8 s », « 1 min 12 », « 2 h 05 ». */
export function lasting(ms: number): string {
  const seconds = Math.max(0, Math.round(ms / 1000));
  if (seconds < 60) return text.seconds(seconds);
  const minutes = Math.floor(seconds / 60);
  const two = (value: number) => `${value}`.padStart(2, "0");
  if (minutes < 60) return text.minutesSeconds(minutes, two(seconds % 60));
  return text.hoursMinutes(Math.floor(minutes / 60), two(minutes % 60));
}
