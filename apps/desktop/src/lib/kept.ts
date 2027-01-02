/**
 * Ce qu'un rechargement voulu ne doit pas perdre, comme un message en cours d'écriture. Gardé le temps de
 * recharger, puis effacé : une fermeture de l'app l'oublie comme avant.
 */
const held = new Map<string, () => Iterable<[string, string]>>();

/** Relit ce que `hold` avait gardé sous ce nom. */
export function kept(name: string): [string, string][] {
  const text = sessionStorage.getItem(name);
  sessionStorage.removeItem(name);
  return text === null ? [] : (JSON.parse(text) as [string, string][]);
}

/** Dit quoi garder sous ce nom au prochain rechargement voulu. */
export function hold(name: string, entries: () => Iterable<[string, string]>): void {
  held.set(name, entries);
}

/** À appeler juste avant de recharger la page. */
export function leave(): void {
  for (const [name, entries] of held) sessionStorage.setItem(name, JSON.stringify([...entries()]));
}
