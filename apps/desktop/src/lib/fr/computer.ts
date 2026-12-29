import { on } from "../platform";

/** L'ordinateur où tourne Merja, dans une phrase puis en tête de phrase. */
export const here = on("ce Mac", "ce PC");
export const Here = on("Ce Mac", "Ce PC");
/** Un portable Mac se ferme, un PC s'éteint. */
export const away = on("fermé", "éteint");
/** Là où le système garde les secrets de Merja. */
export const vault = on("le Trousseau", "le Gestionnaire d’identification");
