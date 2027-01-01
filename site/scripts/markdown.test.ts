import assert from "node:assert/strict";
import test from "node:test";
import { markdown } from "./markdown.ts";

const page = (body: string) =>
  markdown(
    `<!doctype html><html><head><title>Titre : « a »</title><meta name="description" content="Dit &quot;tout&quot;"></head><body>${body}</body></html>`,
    "https://exemple.fr/aide/",
  );

test("l'en-tête reprend le titre, la description et l'adresse", () => {
  assert.match(page("<p>a</p>"), /^---\ntitle: "Titre : « a »"\ndescription: "Dit \\"tout\\""\nurl: https:\/\/exemple\.fr\/aide\/\n---\n\na\n$/);
});

test("ce qui est décor, script ou exemple ne passe pas", () => {
  const text = page(
    '<h1>Un<br>deux</h1><script>alert(1)</script><style>p{}</style><svg><title>logo</title></svg><img src="/a.webp" alt="capture"><p aria-hidden="true">décor</p><div data-md="skip">exemple</div>',
  );
  assert.ok(text.endsWith("---\n\n# Un deux\n"), text);
});

test("les liens du site deviennent absolus, les autres ne changent pas", () => {
  const text = page('<p><a href="/contact/">a</a> <a href="#b">b</a> <a href="mailto:x@y.fr">c</a> <a href="https://z.fr">d</a></p>');
  assert.ok(text.includes("[a](https://exemple.fr/contact/) [b](https://exemple.fr/aide/#b) [c](mailto:x@y.fr) [d](https://z.fr)"), text);
});

test("une puce titrée tient sur une ligne, deux boutons ne se collent pas", () => {
  const text = page('<ul><li><h3>Pare-feu</h3><p>Tout se ferme.</p></li><li><h3>Clé</h3><p>Seule.</p></li></ul><a href="/a/">a</a><a href="/b/">b</a>');
  assert.ok(text.includes("- **Pare-feu** : Tout se ferme.\n- **Clé** : Seule.\n\n[a](https://exemple.fr/a/) [b](https://exemple.fr/b/)"), text);
});

test("questions, liste de noms et tableau gardent leur forme", () => {
  const text = page(
    '<dl><div hidden><dt>Q ?</dt><dd>R.</dd></div></dl><ul data-md="line"><li>A</li> <li><span>B</span></li></ul><table><thead><tr><th>S</th><th>P</th></tr></thead><tbody><tr><td>x|y</td><td>z</td></tr></tbody></table>',
  );
  assert.ok(text.includes("### Q ?\n\nR.\n\nA, B\n\n| S | P |\n| --- | --- |\n| x\\|y | z |"), text);
});
