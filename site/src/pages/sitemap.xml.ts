import { execFileSync } from "node:child_process";
import type { APIRoute } from "astro";
import { site } from "../site.config.ts";

// Chaque page du dossier y entre d'elle-même. / Every page in this folder is listed on its own.
const pages = Object.keys(import.meta.glob("./*.astro"))
  .map((file) => file.slice(2, -".astro".length))
  .map((name) => (name === "index" ? "/" : `/${name}/`))
  .sort();

/** L'accueil est fait de ses composants, les autres pages de leur seul fichier. / The home page is made of its components. */
const sources = (path: string) =>
  path === "/" ? ["src/pages/index.astro", "src/components", "src/questions.ts"] : [`src/pages/${path.slice(1, -1)}.astro`];

/** Date du dernier commit de la page. Inconnue, elle n'est pas écrite. / Date of the page's last commit. Left out when unknown. */
const changed = (path: string) => {
  try {
    const date = execFileSync("git", ["log", "-1", "--format=%cs", "--", ...sources(path)], { encoding: "utf8" }).trim();
    return date && `<lastmod>${date}</lastmod>`;
  } catch {
    return "";
  }
};

export const GET: APIRoute = () => {
  const { url } = site;
  const urls = url === null ? [] : pages.map((path) => `  <url><loc>${new URL(path, url)}</loc>${changed(path)}</url>`);
  return new Response(
    `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls.join("\n")}\n</urlset>\n`,
    { headers: { "content-type": "application/xml; charset=utf-8" } },
  );
};
