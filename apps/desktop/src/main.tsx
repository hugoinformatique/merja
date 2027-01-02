import { LANGUAGES, speak, type Spoken } from "./lib/language";
import { call } from "./lib/transport";
import "./styles/tokens.css";
import "./styles/base.css";
import "./styles/windows.css";

/** Langue de la page si le cœur ne répond pas : il dira lui-même pourquoi une fois l'app affichée. */
const guess = (): Spoken =>
  LANGUAGES.find((one) => one === navigator.language.split("-")[0]) ?? "en";

// La langue d'abord : les textes se lisent au chargement des modules que `start` importe.
const root = document.getElementById("root");
if (root) {
  const state = await call<{ spoken: Spoken }>("state").catch(() => undefined);
  speak(state?.spoken ?? guess());
  const { start } = await import("./start");
  start(root);
}
