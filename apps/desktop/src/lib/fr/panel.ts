import { plural } from "./plural";
import { on } from "../platform";

/** Le panneau de la barre de menus. */
export const panel = {
  title: "Merja",
  label: on("Merja, barre de menus", "Merja, zone de notification"),
  open: "Ouvrir Merja",
  openIn: "Ouvrir dans Merja",
  add: "Nouvelle demande",
  back: "Retour",
  loading: "Chargement",
  groups: {
    asking: "À répondre",
    working: "Au travail",
    done: "Terminé",
    recent: "Sessions récentes",
  },
  state: {
    asking: "Attend votre réponse",
    working: "Au travail",
    done: "Terminé",
    idle: "Au repos",
    interrupted: "Interrompue",
  },
  terminal: "Terminal, s’ouvre dans Merja",
  noServerTitle: "Aucun serveur",
  noServerBody: "Ajoutez un serveur dans Merja pour suivre vos agents d’ici.",
  emptyTitle: "Aucune session",
  emptyBody: "Vos sessions apparaîtront ici.",
  offline: "Hors ligne",
  offlineServer: (name: string) => `${name} est hors ligne`,
  offlineBody: "Ses sessions reviendront avec la liaison.",
  waiting: (count: number) => plural(count, "réponse attendue", "réponses attendues"),
  new: {
    title: "Nouvelle demande",
    project: "Projet",
    noProject: "Dossier personnel",
    tool: "Outil",
    noTool: "Aucun outil avec conversation n’est installé sur ce serveur.",
    text: "Votre demande",
    placeholder: "Décrivez ce que vous voulez faire",
    send: "Envoyer",
    unsent: "Votre demande n’est pas partie. Elle vous attend dans la saisie.",
  },
};
