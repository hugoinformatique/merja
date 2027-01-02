import { readFileSync } from "node:fs";
import { catalog } from "./app";

/** Langue des images du site et du README : `SHOTS_LANGUAGE=en`, le français sans elle. */
const english = process.env.SHOTS_LANGUAGE === "en";
export const system = english ? "en-US" : "fr-FR";
export const words = catalog(system);
export const serverName = english ? "my-server" : "mon-serveur";

const table = JSON.parse(
  readFileSync(new URL("../../../crates/merja-client/dev/en.json", import.meta.url), "utf8"),
) as Record<string, string>;

/** Un texte de la démonstration, tel que le VPS simulé le dit dans cette langue. */
export function demo(french: string): string {
  const said = english ? table[french] : french;
  if (!said) throw new Error(`texte absent de dev/en.json : ${french}`);
  return said;
}
