import { expect, type Page } from "@playwright/test";
import type { Terminal } from "@xterm/xterm";
import { expectScreen, setup, shoot, test } from "./app";

// La page se croit sous Windows. La coque, elle, se prouve sur une vraie machine : `windows.yml`.
test.use({
  demo: true,
  userAgent:
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0",
  permissions: ["clipboard-read", "clipboard-write"],
});

const SHOTS = process.env.SHOTS;

async function shot(page: Page, name: string) {
  if (!SHOTS) return;
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await page.waitForTimeout(400);
    await page.screenshot({ path: `${SHOTS}/windows-${name}-${colorScheme}.png` });
  }
}

/** Commandes visibles qui passent sous les boutons de la fenêtre. */
function covered(page: Page) {
  return page.evaluate(() => {
    const caption = document.querySelector("[data-gesture]")?.parentElement;
    if (!caption) return ["aucun bouton de fenêtre"];
    const zone = caption.getBoundingClientRect();
    return [...document.querySelectorAll<HTMLElement>("button, a, [role=tab], input")]
      .filter((element) => !caption.contains(element) && element.checkVisibility())
      .filter((element) => {
        const box = element.getBoundingClientRect();
        return (
          box.right > zone.left && box.left < zone.right && box.top < zone.bottom && box.bottom > 0
        );
      })
      .map((element) => element.ariaLabel ?? element.innerText);
  });
}

test("boutons de la fenêtre : à droite, libres, et utiles même devant une boîte ouverte", async ({
  page,
  stage,
}) => {
  await page.goto(stage.url);
  const frame = (name: string) => page.locator(`[data-gesture=${name}]`);
  await expect(frame("close")).toBeVisible();
  await shot(page, "1-accueil");
  await setup(page, stage, "done");
  await page.evaluate(() => {
    const seen: string[] = [];
    Object.assign(window, { seen });
    window.addEventListener("merja:shell", (event) => {
      const { gesture } = (event as CustomEvent<{ gesture?: string }>).detail;
      if (gesture) seen.push(gesture);
    });
  });
  const seen = () => page.evaluate(() => (window as unknown as { seen: string[] }).seen);

  const nav = page.getByRole("navigation", { name: "Navigation" });
  await nav.getByRole("button", { name: "Nouvelle session dans atelier-velo" }).click();
  await page.getByRole("menuitem", { name: "Claude Code" }).click();
  await page.getByRole("textbox", { name: "Message à Claude Code" }).waitFor();
  await shot(page, "2-chat");
  expect(await covered(page)).toEqual([]);
  // Barre latérale masquée : les commandes partent du bord, sans la place des feux du Mac.
  await page.keyboard.press("Control+Shift+B");
  const show = page.getByRole("button", { name: "Afficher la barre latérale" });
  expect((await show.boundingBox())?.x).toBeLessThan(24);
  expect(await covered(page)).toEqual([]);
  await shot(page, "3-large");
  await page.setViewportSize({ width: 760, height: 520 });
  expect(await covered(page)).toEqual([]);
  await shot(page, "4-etroite");
  await page.setViewportSize({ width: 1180, height: 760 });
  await page.keyboard.press("Control+Shift+B");

  await frame("maximize").click();
  await page.getByRole("button", { name: "Nouvelle session", exact: true }).first().click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toBeVisible();
  await frame("minimize").click();
  await expect(dialog).toBeVisible();
  await shot(page, "5-boite");
  await frame("close").click();
  expect(await seen()).toEqual(["maximize", "minimize", "close"]);
});

test("terminal : Ctrl+C copie une sélection ou interrompt, Ctrl+V colle", async ({
  page,
  stage,
}) => {
  await setup(page, stage, "done");
  const nav = page.getByRole("navigation", { name: "Navigation" });
  await nav.getByRole("button", { name: "Nouvelle session dans facturation" }).click();
  await page.getByRole("menuitem", { name: "Terminal" }).click();
  await expect(page.locator(".xterm-helper-textarea:focus")).toBeAttached();
  const clipboard = () => page.evaluate(() => navigator.clipboard.readText());
  await page.evaluate(() => navigator.clipboard.writeText("echo colle-$((3+4))"));

  await page.keyboard.press("Control+V");
  await page.keyboard.press("Enter");
  await expectScreen(page, "colle-7");
  await shoot(page, "windows-terminal");

  await page.evaluate(() => {
    const host = [
      ...document.querySelectorAll<HTMLElement & { terminal?: Terminal }>("[data-shown]"),
    ];
    host.find((element) => element.terminal)?.terminal?.selectAll();
  });
  await page.keyboard.press("Control+C");
  expect(await clipboard()).toContain("colle-7");

  // Rien n'est sélectionné : la touche revient au programme, et ne vide pas ce qui est copié.
  await page.keyboard.type("sleep 60; echo jamais\n");
  await page.waitForTimeout(500);
  await page.keyboard.press("Control+C");
  await page.keyboard.type("echo libre-$((5+5))\n");
  await expectScreen(page, "libre-10");
  await page.keyboard.press("Control+Shift+C");
  expect(await clipboard()).toContain("colle-7");
});
