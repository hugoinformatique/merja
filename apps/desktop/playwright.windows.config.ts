import { defineConfig } from "@playwright/test";

/** L'app installée, sur un vrai Windows, face à un vrai Linux : `.github/workflows/windows.yml`. */
export default defineConfig({
  testDir: "windows",
  timeout: 180_000,
  expect: { timeout: 20_000 },
  workers: 1,
  // Une seule app, un seul serveur : chaque parcours reprend là où le précédent s'arrête.
  fullyParallel: false,
  reporter: "list",
});
