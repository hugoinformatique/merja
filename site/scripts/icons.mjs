// Tire de public/favicon.svg les icônes que le SVG ne couvre pas : node scripts/icons.mjs
// Le dessin vient de `docs/images/logo.svg`, écrit par `scripts/icons.mjs` à la racine du dépôt.
import { writeFileSync } from "node:fs";
import sharp from "sharp";

const draw = (size) => sharp("public/favicon.svg", { density: 72 * Math.max(1, size / 200) }).resize(size, size);

/** Un .ico est un sommaire suivi des images, ici en PNG. */
const sizes = [16, 32, 48];
const images = await Promise.all(sizes.map((size) => draw(size).png().toBuffer()));
const head = Buffer.alloc(6 + 16 * sizes.length);
head.writeUInt16LE(1, 2);
head.writeUInt16LE(sizes.length, 4);
let offset = head.length;
images.forEach((image, index) => {
  const at = 6 + 16 * index;
  head[at] = head[at + 1] = sizes[index];
  head.writeUInt16LE(1, at + 4);
  head.writeUInt16LE(32, at + 6);
  head.writeUInt32LE(image.length, at + 8);
  head.writeUInt32LE(offset, at + 12);
  offset += image.length;
});
writeFileSync("public/favicon.ico", Buffer.concat([head, ...images]));

// iOS arrondit lui-même l'icône et noircit ce qui est transparent : fond blanc jusqu'aux bords.
await sharp(await draw(128).png().toBuffer())
  .extend({ top: 26, bottom: 26, left: 26, right: 26, background: "#fff" })
  .flatten({ background: "#fff" })
  .png({ compressionLevel: 9 })
  .toFile("public/apple-touch-icon.png");
