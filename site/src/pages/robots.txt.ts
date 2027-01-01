import type { APIRoute } from "astro";
import { site } from "../site.config.ts";

/**
 * Content-Signal (contentsignals.org) : ce qu'on accepte de l'usage du contenu, une fois lu. / What we accept once the content is read.
 * Recherche, réponses d'un agent et entraînement de modèles : tout est permis. / Search, agent answers and model training: all allowed.
 */
const signals = "Content-Signal: search=yes, ai-input=yes, ai-train=yes";

// Sans adresse publique, le site reste hors des moteurs de recherche. / Without a public address, the site stays out of search.
const text =
  site.url === null
    ? "User-agent: *\nDisallow: /\n"
    : `User-agent: *\n${signals}\nAllow: /\n\nSitemap: ${new URL("/sitemap.xml", site.url)}\n`;

export const GET: APIRoute = () => new Response(text);
