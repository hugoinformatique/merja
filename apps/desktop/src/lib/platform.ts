/** L'ordinateur où tourne l'app. Ni l'un ni l'autre : le pont de développement et ses parcours. */
export const MAC = /Mac|iPhone|iPad/.test(navigator.userAgent);
export const WINDOWS = navigator.userAgent.includes("Windows");

/** Ce qui se dit autrement sur Windows. */
export function on<T>(mac: T, windows: T): T {
  return WINDOWS ? windows : mac;
}
