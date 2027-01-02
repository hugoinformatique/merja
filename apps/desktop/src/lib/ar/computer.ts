import { on } from "../platform";

/** L'ordinateur où tourne Merja, dans une phrase puis en tête de phrase. */
export const here = on("هذا الـ Mac", "هذا الكمبيوتر");
export const Here = on("هذا الـ Mac", "هذا الكمبيوتر");
/** Un portable Mac se ferme, un PC s'éteint. */
export const away = on("مغلق", "مطفأ");
/** Là où le système garde les secrets de Merja. Sans article, comme l'écrivent Apple et Microsoft. */
export const vault = on("سلسلة المفاتيح", "إدارة بيانات الاعتماد");
