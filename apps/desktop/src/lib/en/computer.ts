import { on } from "../platform";

/** L'ordinateur où tourne Merja, dans une phrase puis en tête de phrase. */
export const here = on("this Mac", "this PC");
export const Here = on("This Mac", "This PC");
/** Un portable Mac se ferme, un PC s'éteint. */
export const away = on("closed", "off");
/** Là où le système garde les secrets de Merja. Sans article, comme l'écrivent Apple et Microsoft. */
export const vault = on("Keychain", "Credential Manager");
