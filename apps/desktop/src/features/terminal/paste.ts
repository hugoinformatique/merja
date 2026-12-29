/** Texte collé, sans caractère de contrôle : seuls restent la tabulation et les retours à la ligne. */
export function pasted(text: string): string {
  // eslint-disable-next-line no-control-regex
  return text.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]/g, "");
}

/**
 * Copier et coller hors du Mac, où ⌘ n'existe pas : comme dans le Terminal de Windows, Ctrl+C copie s'il y a
 * une sélection et interrompt le programme sinon. Avec Maj, il ne fait que copier.
 */
export function clipboardGesture(event: KeyboardEvent, selected: boolean): "copy" | "paste" | null {
  if (!event.ctrlKey || event.altKey || event.metaKey) return null;
  const key = event.key.toLowerCase();
  if (key === "v") return "paste";
  if (key === "c" && (selected || event.shiftKey)) return "copy";
  return null;
}
