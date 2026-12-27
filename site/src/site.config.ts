/**
 * Les réglages à changer quand Merja ouvre au public.
 * Un lien laissé à `null` n'apparaît pas sur la page : aucun bouton ne mène nulle part.
 */
export const site: {
  url: string | null;
  download: string | null;
  code: string | null;
  x: string | null;
} = {
  /** Adresse publique, donnée aussi aux aperçus de partage. À `null`, la page reste hors des moteurs de recherche. */
  url: "https://merja.app",
  /** Page de téléchargement de l'app Mac. */
  download: "https://github.com/hugoinformatique/merja/releases/latest",
  /** Dépôt du code source. */
  code: "https://github.com/hugoinformatique/merja",
  /** Compte X où suivre le projet. */
  x: null,
};
