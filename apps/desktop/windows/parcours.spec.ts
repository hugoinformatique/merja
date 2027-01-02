import { expect, test, type Page } from "@playwright/test";
import { execFileSync, spawn } from "node:child_process";
import { createReadStream, globSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { createServer, type Server } from "node:http";
import { basename } from "node:path";
import { configure } from "../tests/app";
import {
  OUT,
  attach,
  expectWritten,
  choose,
  closed,
  keys,
  open,
  powershell,
  quit,
  reach,
  screen,
  server,
  version,
} from "./machine";

const HOST = process.env.ESSAI_HOTE!;
const PASSWORD = process.env.ESSAI_MDP!;
const target = (user: string) => ({ host: HOST, port: 2222, user });

let page: Page;
const nav = () => page.getByRole("navigation", { name: "Navigation" });
const field = () => page.getByRole("textbox", { name: "Message à Claude Code" });
const link = () => nav().getByText("Connecté par SSH");
const start = async (project: string, kind: string) => {
  await nav()
    .getByRole("button", { name: `Nouvelle session dans ${project}` })
    .click();
  await page.getByRole("menuitem", { name: kind }).click();
};

// Après un échec, l'essai reprend dans un nouveau processus : l'app, elle, est peut-être restée ouverte.
test.beforeEach(async () => {
  if (/^[01] /.test(test.info().title)) return;
  page ??= await reach();
  // Une configuration laissée en route par l'essai précédent.
  const back = page.getByRole("button", { name: /^Revenir à/ });
  if (await back.isVisible()) await back.click();
});
test.afterEach(async () => {
  const name = test
    .info()
    .title.split(" :")[0]!
    .replaceAll(/[^a-z0-9]+/gi, "-");
  await screen(`parcours-${name}`);
});

// Le Windows de GitHub est en anglais. La suite se lit en français, comme chez qui l'a choisi.
test("0 langue : celle de Windows, icône comprise, puis celle choisie", async () => {
  page = await open();
  await expect(page.locator("html")).toHaveAttribute("lang", "en");
  await expect(page.getByRole("button", { name: /^On a VPS/ })).toBeVisible();
  await screen("anglais");
  await quit("Quit Merja");
  choose("fr");
});

test("1 configuration : mot de passe, agent installé, serveur prêt", async () => {
  page = await open();
  await configure(page, target("essai"), PASSWORD);
  await expect(link()).toBeVisible();
  await expect(nav().getByText("atelier-velo").first()).toBeVisible();
});

test("2 chat : un message part et la réponse arrive", async () => {
  await start("atelier-velo", "Claude Code");
  await expect(field()).toBeFocused();
  await keys("Bonjour depuis Windows{ENTER}");
  const log = page.getByRole("log");
  await expect(log).toContainText("Reçu : Bonjour depuis Windows");
});

test("3 terminal : Ctrl+V et Ctrl+C avec le presse-papiers de Windows", async () => {
  await start("facturation", "Terminal");
  await expect(page.locator(".xterm-helper-textarea:focus")).toBeAttached();
  await powershell("-Command", "Set-Clipboard -Value 'echo colle-$((3+4)) é€ | tee ~/colle'");
  await keys("^v{ENTER}");
  await expectWritten("colle", "colle-7 é€");

  // Trois clics prennent la ligne, comme dans n'importe quel terminal.
  const box = (await page.locator(".xterm-screen").last().boundingBox())!;
  await page.mouse.click(box.x + 30, box.y + 27, { clickCount: 3 });
  await keys("^c");
  const copied = () => powershell("-Command", "Get-Clipboard -Raw");
  await expect.poll(copied).toContain("colle-7 é€");

  await keys("sleep 90{ENTER}");
  await keys("^c");
  await keys("echo libre | tr a-z A-Z | tee {~}/libre{ENTER}");
  await expectWritten("libre", "LIBRE");
  expect(await copied()).toContain("colle-7");

  const image =
    "Add-Type -AssemblyName System.Drawing, System.Windows.Forms;" +
    "[System.Windows.Forms.Clipboard]::SetImage((New-Object System.Drawing.Bitmap 640, 400))";
  await powershell("-Command", image);
  await keys("file ");
  await keys("^v");
  // Le chemin n'arrive qu'une fois l'image envoyée au serveur.
  await page.waitForTimeout(3000);
  await keys(" | tee {~}/image{ENTER}");
  await expectWritten("image", "PNG image data, 640 x 400");
});

test("4 coupure : la liaison revient seule, le terminal avec elle", async () => {
  await server("root", "systemctl stop ssh.socket ssh.service; pkill -f '^sshd' || true");
  await expect(link()).toBeHidden({ timeout: 60_000 });
  await screen("coupure");
  await server("root", "systemctl start ssh.socket");
  await expect(link()).toBeVisible({ timeout: 90_000 });
  await page.locator(".xterm-helper-textarea").last().focus();
  await keys("echo retour | tr a-z A-Z | tee {~}/retour{ENTER}");
  await expectWritten("retour", "RETOUR", 30_000);
});

test("5 relance : ni mot de passe ni configuration à refaire", async () => {
  await quit();
  page = await open();
  await expect(link()).toBeVisible({ timeout: 60_000 });
  await expect(page.getByRole("tab")).toHaveCount(2);
});

test("6 dictée : le micro s'ouvre et le texte rejoint le message", async () => {
  // Un service de dictée factice, là où un vrai serait : sur le serveur.
  const service =
    'require("http").createServer((q,r)=>{let n=0;q.on("data",d=>n+=d.length);q.on("end",()=>{require("fs").appendFileSync("/tmp/dictee",n+"\\n");r.setHeader("content-type","application/json");r.end(JSON.stringify({text:"relance les tests"}))})}).listen(8765,"127.0.0.1")';
  await server("essai", `nohup setsid node -e '${service}' >/dev/null 2>&1 & sleep 1`);
  await page.getByRole("tab").first().click();
  await expect(field()).toBeVisible();
  await page.getByRole("button", { name: "Dicter", exact: true }).click();
  const choice = page.getByRole("dialog", { name: "Dictée" });
  await choice.getByRole("radio", { name: "Mon serveur" }).click();
  await choice.getByLabel("Adresse").fill("http://127.0.0.1:8765");
  await choice.getByRole("button", { name: "Essayer et enregistrer" }).click();
  await expect(choice).toHaveCount(0);
  await page.getByRole("button", { name: "Dicter", exact: true }).click();
  await page.waitForTimeout(2500);
  await screen("dictee-ecoute");
  await page.getByRole("button", { name: "Terminer la dictée" }).click();
  await expect(field()).toHaveValue(/relance les tests/);
  const heard = (await server("essai", "tail -1 /tmp/dictee")).trim();
  expect(Number(heard)).toBeGreaterThan(40_000);
  await field().fill("");
});

/** Ajoute un serveur où seule une clé tenue par un agent SSH ouvre la porte. */
async function byAgent(user: string) {
  const menu = nav().getByRole("button", { name: /Connecté par SSH/ });
  await menu.click();
  await page.getByRole("menuitem", { name: "Ajouter un serveur" }).click();
  await page.getByRole("button", { name: /^Sur un VPS/ }).click();
  await page.getByLabel("Adresse du serveur").fill(HOST);
  await page.getByLabel("Port SSH").fill("2222");
  await page.getByLabel("Utilisateur").fill(user);
  await page.getByRole("button", { name: "Continuer" }).click();
  await page.getByRole("radio", { name: "Clé SSH" }).click();
  await page.getByRole("button", { name: "Se connecter" }).click();
  await expect(page.getByRole("button", { name: "Continuer avec SSH" })).toBeVisible({
    timeout: 40_000,
  });
  await screen(`agent-${user}`);
  await page.getByRole("button", { name: /^Revenir à/ }).click();
  await expect(link()).toBeVisible();
}

// Dans le dossier personnel, fermé aux autres comptes : OpenSSH refuse une clé lisible par tous.
const key = (name: string) => `${process.env.USERPROFILE}\\essai-${name}`;
async function newKey(name: string) {
  execFileSync("ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-C", name, "-f", key(name)]);
  const line = readFileSync(`${key(name)}.pub`, "utf8").trim();
  await server(
    name,
    `mkdir -p -m 700 ~/.ssh && echo '${line}' > ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys`,
  );
}

test("7 agent OpenSSH : la clé qu'il garde suffit", async () => {
  await newKey("openssh");
  await powershell(
    "-Command",
    "Set-Service ssh-agent -StartupType Manual; Start-Service ssh-agent",
  );
  execFileSync("C:\\Windows\\System32\\OpenSSH\\ssh-add.exe", [key("openssh")]);
  // Le fichier parti, seul l'agent peut encore signer.
  rmSync(key("openssh"));
  await byAgent("openssh");
  await powershell("-Command", "Stop-Service ssh-agent");
});

test("8 Pageant : la clé qu'il garde suffit", async () => {
  await newKey("pageant");
  const pem = readFileSync(key("pageant")).toString("base64");
  const convert = `cd $(mktemp -d) && umask 077 && echo ${pem} | base64 -d > cle && puttygen cle -O private -o cle.ppk && base64 -w0 cle.ppk`;
  const file = `${key("pageant")}.ppk`;
  writeFileSync(file, Buffer.from(await server("pageant", convert), "base64"));
  rmSync(key("pageant"));
  spawn("pageant.exe", [file], { detached: true, stdio: "ignore" }).unref();
  await page.waitForTimeout(3000);
  rmSync(file);
  // L'outil de PuTTY d'abord : s'il échoue, c'est l'essai qui est mal préparé, pas l'app.
  const print = await server(
    "root",
    "ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub | cut -d' ' -f2",
  );
  const login = ["-batch", "-agent", "-hostkey", print, "-P", "2222", `pageant@${HOST}`, "whoami"];
  expect(execFileSync("plink.exe", login, { encoding: "utf8" })).toContain("pageant");
  await byAgent("pageant");
});

test.describe("9 mise à jour", () => {
  const setup = globSync(`${process.env.ESSAI_SUIVANTE}/*-setup.exe`)[0] ?? "";
  const NEXT = "99.0.0";
  let shop: Server;

  test.beforeAll(async () => {
    const name = basename(setup);
    const script = ["../../scripts/update-manifest.mjs", "--arch", "windows", "--archive", setup];
    const url = `https://exemple.org/${name}`;
    execFileSync("node", [
      ...script,
      "--version",
      NEXT,
      "--url",
      url,
      "--out",
      `${OUT}/latest.json`,
    ]);
    const manifest = readFileSync(`${OUT}/latest.json`, "utf8").replace(
      "https://exemple.org",
      "http://127.0.0.1:8137",
    );
    shop = createServer((request, response) => {
      if (request.url === "/latest.json") return response.end(manifest);
      response.setHeader("content-length", statSync(setup).size);
      createReadStream(setup).pipe(response);
    });
    await new Promise<void>((done) => shop.listen(8137, "127.0.0.1", done));
  });
  test.afterAll(() => shop.close());

  const updated = () => expect.poll(version, { timeout: 90_000 }).toBe(NEXT);

  test("9a automatique : quitter l'installe, rien n'est à refaire", async () => {
    const before = await version();
    expect(before).not.toBe(NEXT);
    await quit();
    page = await open();
    await nav().getByRole("button", { name: "Réglages" }).click();
    await page
      .getByRole("checkbox", { name: "Installer les mises à jour automatiquement" })
      .click();
    await expect(page.getByText(`Merja ${NEXT} s’installe quand vous relancez l’app`)).toBeVisible({
      timeout: 60_000,
    });
    await screen("maj-prete");
    expect(await version()).toBe(before);
    await quit();
    await updated();
    await new Promise((done) => setTimeout(done, 4000));
    // Quitter reste quitter : l'installateur ne rouvre rien.
    await closed();
    page = await open();
    await expect(link()).toBeVisible({ timeout: 60_000 });
    await expect(page.getByRole("tab")).toHaveCount(2);
  });

  test("9b d'un clic : l'app se ferme, se remplace et se rouvre", async () => {
    await nav().getByRole("button", { name: "Réglages" }).click();
    await page
      .getByRole("checkbox", { name: "Installer les mises à jour automatiquement" })
      .click();
    // Dans les réglages, l'annonce attend qu'on en sorte.
    await page.getByRole("tab").first().click();
    await quit();
    const first = globSync(`${process.env.ESSAI_ACTUELLE}/*-setup.exe`)[0]!;
    execFileSync(first, ["/S"]);
    expect(await version()).not.toBe(NEXT);
    page = await open();
    const card = page.getByRole("status", { name: "Nouvelle mise à jour disponible" });
    await expect(card).toContainText(`Merja ${NEXT}`, { timeout: 60_000 });
    await screen("maj-proposee");
    await card.getByRole("button", { name: "Mettre à jour" }).click();
    await updated();
    page = await attach();
    await expect(link()).toBeVisible({ timeout: 60_000 });
    await expect(page.getByRole("tab")).toHaveCount(2);
  });
});
