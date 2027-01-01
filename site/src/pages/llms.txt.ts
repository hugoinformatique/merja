import type { APIRoute } from "astro";
import { site } from "../site.config.ts";

/** Le site en une page pour un agent (llmstxt.org). À relire quand une app change d'état, comme `questions.ts`. */
const text = (url: string) => {
  const page = (path: string) => new URL(`${path}index.md`, url).href;
  const docs = site.code && `${site.code}/blob/main`;
  return `# Merja

> Merja est une app Mac et Windows, gratuite et libre (Apache 2.0), qui fait travailler Claude Code, Codex et d’autres outils IA sur votre propre serveur Linux. Vous fermez l’ordinateur, le travail continue.

- Il faut un Mac (macOS 13 ou plus récent) ou un PC (Windows 10 ou 11, 64 bits), un serveur Linux accessible en SSH, et un compte chez l’éditeur de l’outil IA. Merja ne vend ni abonnement ni crédits.
- Claude Code, Codex, Mistral Vibe et Gemini CLI ont le chat, et les deux premiers le suivi de consommation. Les autres outils s’ouvrent dans un terminal.
- L’app parle directement au serveur, par SSH ou Tailscale. Elle n’envoie aucune statistique d’usage.
- L’app iPhone et Apple Watch est en cours de validation chez Apple pour l’App Store.
- L’interface de l’app et ce site sont en français. La documentation existe aussi en anglais.
- Merja est édité par Hugo Informatique et n’a aucun lien avec Apple, Anthropic ni OpenAI.

## Pages

- [Accueil](${page("/")}): fonctions, outils pris en charge, protection du serveur, prérequis et questions fréquentes
- [À propos](${page("/a-propos/")}): qui édite Merja, son prix et l’état de chaque app
- [Aide](${page("/aide/")}): relier un iPhone et régler les pannes courantes
- [Contact](${page("/contact/")}): adresse e-mail, tickets et signalement d’une faille
${
  site.download || docs
    ? `
## Installer et utiliser

${[
  site.download && `- [Téléchargement](${site.download}): installateurs Mac et Windows, notes de version`,
  docs && `- [Documentation en français](${docs}/docs/fr/README.md): app, agent, iPhone et Windows`,
  docs && `- [Documentation in English](${docs}/docs/en/README.md): app, agent, iPhone and Windows`,
  docs && `- [Code source](${site.code}): app, agent et historique des versions`,
]
  .filter(Boolean)
  .join("\n")}
`
    : ""
}
## Optional

- [Confidentialité](${page("/confidentialite/")}): ce que Merja envoie, à qui, et ce qui reste chez vous
- [Conditions d’utilisation](${page("/conditions/")})
- [Mentions légales](${page("/mentions-legales/")})
`;
};

export const GET: APIRoute = () => new Response(site.url ? text(site.url) : "");
