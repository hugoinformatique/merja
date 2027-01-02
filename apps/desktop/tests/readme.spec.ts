import { expect, type Page } from "@playwright/test";
import { setup, test } from "./app";
import { demo, serverName, system, words } from "./shots";

// Images du README, refaites à la demande : README_SHOTS=dossier npx playwright test readme
const OUT = process.env.README_SHOTS;
test.skip(!OUT, "captures à la demande : README_SHOTS=dossier npx playwright test readme");
test.use({
  demo: true,
  system,
  locale: system,
  deviceScaleFactor: 2,
  viewport: { width: 1180, height: 740 },
});

async function shoot(page: Page, name: string) {
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await page.waitForTimeout(600);
    await page.screenshot({ path: `${OUT}/${name}-${colorScheme}.png` });
  }
  await page.emulateMedia({ colorScheme: "light" });
}

test("images du README", async ({ page, stage }) => {
  test.setTimeout(180_000);
  // Une densité d'écran seulement simulée fausse le rendu WebGL du terminal : il passe par le DOM.
  await page.addInitScript(() => {
    const prototype = HTMLCanvasElement.prototype;
    const { value } = Object.getOwnPropertyDescriptor(prototype, "getContext") as {
      value: (...args: unknown[]) => unknown;
    };
    Object.defineProperty(prototype, "getContext", {
      value: function (this: HTMLCanvasElement, ...args: unknown[]) {
        return String(args[0]).startsWith("webgl") ? null : value.apply(this, args);
      },
    });
  });
  const { assistants, library, pulls, setup: steps, shell } = words;
  await page.goto(stage.url);
  await page.getByRole("button", { name: new RegExp(`^${steps.place.vps.title}`) }).waitFor();
  await page.waitForTimeout(800);
  await shoot(page, "accueil");

  await setup(page, stage, "done");
  const nav = page.getByRole("navigation", { name: shell.nav.label });
  await nav.getByRole("button", { name: shell.nav.settings }).click();
  await page.getByLabel(shell.settings.serverName).fill(serverName);
  await page.getByRole("button", { name: shell.session.save }).click();
  await expect(nav.getByText(serverName)).toBeVisible();
  await page.getByText(new RegExp(`^${assistants.more(99).replace("99", "\\d+")}$`)).click();
  await page.getByRole("heading", { name: shell.settings.tools }).evaluate((title) => {
    title.scrollIntoView({ block: "start" });
  });
  await page.mouse.wheel(0, -70);
  await shoot(page, "outils");

  await nav.getByRole("button", { name: shell.nav.library }).click();
  await expect(page.getByRole("heading", { name: library.themes.interface })).toBeVisible();
  await shoot(page, "skills");
  await nav.getByRole("button", { name: shell.nav.usage, exact: true }).click();
  await expect(page.getByRole("meter").first()).toBeVisible();
  await shoot(page, "consommation");

  await nav.getByRole("button", { name: new RegExp(`^${shell.nav.pulls}`) }).click();
  const title = demo("Prévenir par SMS la veille du rendez-vous");
  await page.getByRole("button", { name: new RegExp(`^${title}`) }).click();
  await expect(page.getByText(pulls.reviews.waiting(["camille"]))).toBeVisible();
  await shoot(page, "pulls");

  await nav.getByRole("button", { name: "atelier-velo", exact: false }).first().click();
  await page.getByRole("button", { name: shell.session.new, exact: true }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("radio", { name: "Claude Code" }).click();
  await dialog.getByRole("radio", { name: shell.session.modes.chat }).click();
  await dialog.getByRole("button", { name: shell.session.open }).click();
  await page.getByRole("textbox").first().waitFor();
  await page.waitForTimeout(2500);
  await page.waitForTimeout(6000);
  await shoot(page, "chat");
  await page.getByRole("radio", { name: shell.session.modes.terminal }).click();
  await page.waitForTimeout(1500);
  await shoot(page, "terminal");
});
