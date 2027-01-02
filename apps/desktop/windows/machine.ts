import { chromium, expect, type Page } from "@playwright/test";
import { execFile, spawn } from "node:child_process";
import { mkdirSync, openSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

const run = promisify(execFile);
const ROOT = fileURLToPath(new URL("../../..", import.meta.url));
const DEBUG_PORT = 9222;
export const OUT = resolve(process.env.PREUVE ?? "preuve");
export const APP = `${process.env.LOCALAPPDATA}\\Merja\\merja-desktop.exe`;
mkdirSync(OUT, { recursive: true });

/** Lancé par le Windows de la machine, avec le presse-papiers et les fenêtres de l'utilisateur. */
export async function powershell(...args: string[]): Promise<string> {
  const { stdout } = await run("pwsh.exe", ["-NoProfile", "-STA", ...args]);
  return stdout.replaceAll("\r", "").trimEnd();
}
const act = (...args: string[]) => powershell("-File", `${ROOT}/scripts/windows-act.ps1`, ...args);
/** Vraies frappes, reçues par la fenêtre au premier plan. */
export const keys = (text: string) => act("-Keys", text);
export const screen = (name: string) => act("-Save", `${OUT}/${name}.png`);

/** Commande lancée sur le serveur Linux, à côté de l'app. `-e` : aucun autre shell ne relit le texte. */
export async function server(user: string, script: string): Promise<string> {
  const { stdout } = await run("wsl.exe", [
    "-d",
    "Ubuntu-24.04",
    "-u",
    user,
    "-e",
    "bash",
    "-c",
    script,
  ]);
  return stdout.trimEnd();
}

/** Ce qu'une commande tapée dans l'app a écrit sur le serveur : la preuve que le shell l'a reçue. */
export const expectWritten = (name: string, text: string, timeout = 20_000) =>
  expect
    .poll(() => server("essai", `cat ~/${name} 2>/dev/null || true`), { timeout })
    .toContain(text);

const answers = () =>
  fetch(`http://127.0.0.1:${DEBUG_PORT}/json/version`).then(
    (response) => response.ok,
    () => false,
  );

/** Rejoint la page de la grande fenêtre dans l'app ouverte. */
export async function attach(): Promise<Page> {
  await expect.poll(answers, { timeout: 90_000 }).toBe(true);
  const browser = await chromium.connectOverCDP(`http://127.0.0.1:${DEBUG_PORT}`);
  let main: Page | undefined;
  const find = async () => {
    for (const page of browser.contexts().flatMap((context) => context.pages()))
      if (await page.locator("[data-gesture=close]").count()) main = page;
    return Boolean(main);
  };
  await expect.poll(find, { timeout: 60_000 }).toBe(true);
  main!.setDefaultTimeout(20_000);
  return main!;
}

/** Ouvre l'app installée. Son moteur accepte d'être piloté par un réglage de la machine : `windows.yml`. */
export async function open(): Promise<Page> {
  const log = openSync(`${OUT}/merja.log`, "a");
  const env = {
    ...process.env,
    MERJA_LOG: "warn,merja_client=debug,merja_desktop=info,pageant=debug",
  };
  spawn(APP, [], { detached: true, stdio: ["ignore", log, log], env }).unref();
  return attach();
}

/** L'app déjà ouverte, sinon une nouvelle. */
export const reach = async () => ((await answers()) ? attach() : open());

export async function closed(): Promise<void> {
  const left = () =>
    powershell("-Command", "@(Get-Process merja-desktop -ErrorAction Ignore).Count");
  await expect.poll(left, { timeout: 30_000 }).toBe("0");
}

/** Le choix de Réglages, Langue, qui demande un serveur configuré : écrit ici comme l'app l'écrit. */
export const choose = (language: string) =>
  writeFileSync(
    `${process.env.LOCALAPPDATA}\\fr.hugoinformatique.merja\\language.json`,
    JSON.stringify(language),
  );

/** Clic droit sur l'icône près de l'horloge, puis ce choix. */
export async function quit(words = "Quitter Merja"): Promise<void> {
  await act("-Menu", words);
  await closed();
}

export const version = () =>
  powershell("-Command", `(Get-Item '${APP}').VersionInfo.ProductVersion`);
