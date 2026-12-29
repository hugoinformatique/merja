import type { APIRoute } from "astro";
import { site } from "../site.config.ts";

// Sans adresse publique, le site reste hors des moteurs de recherche. / Without a public address, the site stays out of search.
const text =
  site.url === null ? "User-agent: *\nDisallow: /\n" : `User-agent: *\nAllow: /\n\nSitemap: ${new URL("/sitemap.xml", site.url)}\n`;

export const GET: APIRoute = () => new Response(text);
