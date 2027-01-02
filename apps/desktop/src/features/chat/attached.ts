/** Chemin d'un fichier déposé pour une session, tel que l'agent l'ajoute à un message. */
const KEPT = /^\/.*\/files\/[^/]+\/[0-9a-f]{32}\/([^/]+)$/;
/**
 * Ce que l'agent dit à l'outil après le chemin d'un PDF, selon qu'il en a tiré le texte ou non. Une conversation
 * garde la langue du jour où elle a été écrite : toutes se lisent, quelle que soit celle de l'app.
 */
const TOLD =
  / \((?:original, seulement si le texte ne suffit pas|aucun texte à extraire, à ouvrir tel quel|original, only if the text is not enough|no text to extract, open it as is)\)$/;
/** Ce que l'agent écrit quand le message n'est fait que de fichiers. */
const ALONE = /^(?:Fichiers? joints? :|Attached files?:)$/;

export interface Joined {
  name: string;
  /** Le serveur a posé son texte à côté de lui. */
  extracted: boolean;
}

/** Sépare le texte d'un message des fichiers joints à sa suite, montrés par leur seul nom. */
export function attached(message: string): { text: string; files: Joined[] } {
  const lines = message.trimEnd().split("\n");
  const found: { path: string; name: string }[] = [];
  let path: string;
  let name: string | undefined;
  while ((name = KEPT.exec((path = (lines.at(-1) ?? "").replace(TOLD, "")))?.[1])) {
    found.unshift({ path, name });
    lines.pop();
  }
  if (found.length === 0) return { text: message, files: [] };
  if (ALONE.test(lines.at(-1) ?? "")) lines.pop();
  // Chaque envoi a son dossier : un `.md` joint par l'utilisateur n'est jamais à côté d'un autre.
  const paths = new Set(found.map((one) => one.path));
  const files = found
    .filter((one) => !(one.path.endsWith(".md") && paths.has(one.path.slice(0, -3))))
    .map((one) => ({ name: one.name, extracted: paths.has(`${one.path}.md`) }));
  return { text: lines.join("\n"), files };
}
