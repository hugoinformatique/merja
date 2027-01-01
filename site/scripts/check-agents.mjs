/**
 * Ce qu'un agent reçoit du site servi : node scripts/check-agents.mjs [https://merja.app]
 * Les en-têtes dépendent du serveur web : à rejouer après chaque mise en ligne.
 */
const base = process.argv[2] ?? "https://merja.app";
const get = (path, accept) => fetch(new URL(path, base), { headers: accept ? { accept } : {} });
const type = (answer) => answer.headers.get("content-type") ?? "";
const browser = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8";

// Au caractère près : LiteSpeed a déjà envoyé des barres obliques qu’Apache n’envoyait pas.
const link = '</llms.txt>; rel="describedby"; type="text/plain", <index.md>; rel="alternate"; type="text/markdown"';

let failed = 0;
const check = (name, ok, seen = "") => {
  if (!ok) failed++;
  console.log(`${ok ? "ok    " : "ÉCHEC "} ${name}${ok || !seen ? "" : ` : ${seen}`}`);
};

// Deux tours : au second, un cache mal réglé servirait le Markdown à un navigateur, ou l'inverse.
for (const round of [1, 2]) {
  for (const path of ["/", "/aide/"]) {
    const markdown = await get(path, "text/markdown");
    const text = await markdown.text();
    check(`${path} en Markdown sur demande, tour ${round}`, type(markdown).startsWith("text/markdown") && text.startsWith("---\ntitle:"), type(markdown));
    const html = await get(path, browser);
    check(`${path} en HTML au navigateur, tour ${round}`, type(html).startsWith("text/html") && (await html.text()).startsWith("<!DOCTYPE html>"), type(html));
    check(`${path} annonce Vary: Accept`, /\baccept\b(?!-)/i.test(html.headers.get("vary") ?? ""), html.headers.get("vary"));
    check(`${path} annonce llms.txt et le Markdown par Link`, html.headers.get("link") === link, html.headers.get("link"));
  }
}

const home = await (await get("/", browser)).text();
const blocks = [...home.matchAll(/<script type="application\/ld\+json">(.*?)<\/script>/gs)].map(([, json]) => JSON.parse(json));
const nodes = blocks.flatMap((block) => block["@graph"] ?? [block]);
const kinds = nodes.map((node) => node["@type"]);
check("JSON-LD : éditeur, site, app et questions", ["Organization", "WebSite", "SoftwareApplication", "FAQPage"].every((kind) => kinds.includes(kind)), kinds.join(", "));
const publisher = nodes.find((node) => node["@type"] === "Organization") ?? {};
check("JSON-LD : adresse e-mail et profils de l'éditeur", Boolean(publisher.email && publisher.sameAs?.length));
for (const path of ["/a-propos/", "/contact/", "/mentions-legales/"]) {
  check(`${path} liée depuis l'accueil et servie`, home.includes(`href="${path}"`) && (await get(path)).ok);
}

const llms = await get("/llms.txt");
const list = await llms.text();
check("llms.txt servi en UTF-8", llms.ok && /utf-8/i.test(type(llms)) && list.startsWith("# Merja"), `${llms.status} ${type(llms)}`);
for (const [, link] of list.matchAll(/\]\((https:\/\/merja\.app[^)]*)\)/g)) {
  const path = new URL(link).pathname;
  const answer = await get(path);
  check(`${path} servi`, answer.ok && type(answer).startsWith("text/markdown"), `${answer.status} ${type(answer)}`);
}

check("robots.txt : Content-Signal", /^Content-Signal: .*search=/m.test(await (await get("/robots.txt")).text()));
const urls = (await (await get("/sitemap.xml")).text()).match(/<url>.*?<\/url>/gs) ?? [];
const undated = urls.filter((url) => !/<lastmod>\d{4}-\d{2}-\d{2}<\/lastmod>/.test(url));
check("sitemap : une date par page", urls.length > 0 && undated.length === 0, undated.join(" ") || "vide");

console.log(failed ? `\n${failed} contrôle(s) en échec` : "\nTout passe");
process.exitCode = failed ? 1 : 0;
