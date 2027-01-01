import { readFile, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import domino from "@mixmark-io/domino";
import type { AstroIntegration } from "astro";
import Turndown from "turndown";

/**
 * Chaque page existe aussi en Markdown, à côté d'elle : `index.html`, `index.md`.
 * Elle est tirée du HTML construit, jamais réécrite : les deux disent toujours la même chose.
 *
 * `data-md="skip"` : navigation ou exemple animé, sans intérêt hors de la page.
 * `data-md="line"` : liste de noms, écrite sur une ligne.
 */
export function markdown(html: string, url: string): string {
  const page = domino.createDocument(html);
  const title = page.title;
  const description = page.querySelector('meta[name="description"]')?.getAttribute("content") ?? "";
  for (const node of Array.from(page.querySelectorAll('script, style, svg, img, canvas, [aria-hidden="true"], [data-md="skip"]'))) node.remove();
  for (const link of Array.from(page.querySelectorAll("a[href]"))) {
    const to = link.getAttribute("href")!;
    // Une ancre reste une ancre de la page, pas du fichier Markdown.
    if (!/^[a-z]+:/i.test(to)) link.setAttribute("href", new URL(to, url).href);
    // Deux boutons côte à côte : l'espace entre eux vient du CSS.
    if (link.nextSibling?.nodeName === "A") link.parentNode!.insertBefore(page.createTextNode(" "), link.nextSibling);
  }

  const turndown = new Turndown({ headingStyle: "atx", bulletListMarker: "-", hr: "---" });
  turndown.addRule("br", { filter: "br", replacement: () => " " });
  turndown.addRule("question", { filter: "dt", replacement: (text) => `\n\n### ${text}\n\n` });
  turndown.addRule("answer", { filter: "dd", replacement: (text) => `\n\n${text}\n\n` });
  // Une puce qui commence par un titre : « - **Titre** : texte ».
  turndown.addRule("titled", {
    filter: (node) => node.nodeName === "LI" && node.firstElementChild?.nodeName === "H3",
    replacement: (_, node) => {
      const [title, ...rest] = Array.from((node as Element).children).map(words);
      return `- **${title}** : ${rest.join(" ")}\n`;
    },
  });
  turndown.addRule("line", {
    filter: (node) => node.getAttribute("data-md") === "line",
    replacement: (_, node) => `\n\n${Array.from(node.querySelectorAll("li")).map(words).join(", ")}\n\n`,
  });
  turndown.addRule("table", {
    filter: "table",
    replacement: (_, node) => {
      const [head, ...rows] = Array.from(node.querySelectorAll("tr")).map((row) => Array.from(row.querySelectorAll("th, td")).map(words));
      const line = (cells: string[]) => `| ${cells.map((cell) => cell.replace(/\|/g, "\\|")).join(" | ")} |`;
      return `\n\n${[line(head), line(head.map(() => "---")), ...rows.map(line)].join("\n")}\n\n`;
    },
  });

  const head = [`title: ${JSON.stringify(title)}`, `description: ${JSON.stringify(description)}`, `url: ${url}`];
  return `---\n${head.join("\n")}\n---\n\n${turndown.turndown(page.body as unknown as HTMLElement).trim()}\n`;
}

const words = (node: { textContent: string | null }) => (node.textContent ?? "").trim().replace(/\s+/g, " ");

/** À la fin du build, écrit la version Markdown de toutes les pages. */
export function markdownPages(site: string): AstroIntegration {
  return {
    name: "markdown-pages",
    hooks: {
      "astro:build:done": async ({ dir, pages }) => {
        for (const { pathname } of pages) {
          const html = await readFile(fileURLToPath(new URL(`${pathname}index.html`, dir)), "utf8");
          await writeFile(fileURLToPath(new URL(`${pathname}index.md`, dir)), markdown(html, new URL(pathname, site).href));
        }
      },
    },
  };
}
