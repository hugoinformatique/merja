import type { APIRoute } from "astro";
import { site } from "../site.config.ts";

/**
 * Content-Signal (contentsignals.org) : ce qu'on accepte de l'usage du contenu, une fois lu. / What we accept once the content is read.
 * Recherche et réponses d'un agent, oui ; entraînement de modèles, non. / Search and agent answers, yes; model training, no.
 */
const signals = "Content-Signal: search=yes, ai-input=yes, ai-train=no";

// Sans adresse publique, le site reste hors des moteurs de recherche. / Without a public address, the site stays out of search.
const text =
  site.url === null
    ? "User-agent: *\nDisallow: /\n"
    : `User-agent: *\n${signals}\nAllow: /\n\nSitemap: ${new URL("/sitemap.xml", site.url)}\n`;

export const GET: APIRoute = () => new Response(text);
