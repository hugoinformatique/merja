# Page de présentation / Landing page

Page statique en Astro, en français. / Static Astro page, in French.

```sh
npm ci
npm run dev      # développement / development
npm run check    # types
npm test         # la géométrie des cases, la conversion en Markdown / the geometry of the cells, the Markdown conversion
npm run build    # sortie dans dist/ / output in dist/
```

- Réglages avant mise en ligne / Settings before going live : `src/site.config.ts`
- Direction et vérifications / Direction and checks : [DESIGN-BRIEF.md](DESIGN-BRIEF.md)
- Références / References : [DESIGN-REFERENCES.md](DESIGN-REFERENCES.md)
- Images et droits / Images and rights : [ASSET-SOURCES.md](ASSET-SOURCES.md)

## Ce que lisent les agents / What agents read

- Chaque page existe en Markdown, à côté de son HTML (`index.md`), tirée du HTML construit par `scripts/markdown.ts`. `data-md="skip"`
  en retire un exemple animé ou une navigation.
  / Every page also exists in Markdown next to its HTML (`index.md`), made from the built HTML by `scripts/markdown.ts`.
  `data-md="skip"` leaves out an animated example or a navigation.
- `src/schema.ts` : JSON-LD. `src/pages/llms.txt.ts` : résumé du site, à relire quand une app change d'état.
  / `src/schema.ts`: JSON-LD. `src/pages/llms.txt.ts`: site summary, to review when an app changes state.
- `public/.htaccess` : Markdown sur demande (`Accept: text/markdown`), en-têtes `Link` et `Vary`. Il doit partir avec le site. Si le
  serveur a déjà un `.htaccess`, ajouter ces règles au sien.
  / `public/.htaccess`: Markdown on request, `Link` and `Vary` headers. It ships with the site. If the server already has an
  `.htaccess`, add these rules to it.
- Les dates du plan du site viennent de Git : enregistrer les changements avant de construire.
  / Sitemap dates come from Git: commit the changes before building.
- Aucune carte de serveur MCP : Merja n'a pas de serveur MCP public. / No MCP server card: Merja has no public MCP server.

Après chaque mise en ligne / After each release : `node scripts/check-agents.mjs https://merja.app`

## Captures / Screenshots

Refaire les captures de l'app / Retake the app screenshots, depuis / from `apps/desktop` :

```sh
SITE_SHOTS=/tmp/captures SITE_FONTS="$PWD/../../site/node_modules" npx playwright test site
cd ../../site && node scripts/images.mjs /tmp/captures
```

Après un changement de / After a change to `public/favicon.svg` : `node scripts/icons.mjs`.
