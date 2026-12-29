import react from "@vitejs/plugin-react";
import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";

export default defineConfig(({ mode }) => ({
  plugins: [react()],
  resolve: { alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) } },
  clearScreen: false,
  server: {
    port: 1420,
    strictPort: true,
    host: "127.0.0.1",
    fs: { allow: [".", "../../releases"] },
  },
  define: {
    // Le pont de développement n'existe pas dans une app livrée.
    __BRIDGE__: JSON.stringify(mode === "bridge" ? (process.env.MERJA_BRIDGE ?? "self") : ""),
  },
  build: {
    outDir: mode === "bridge" ? "dist-bridge" : "dist",
    // WebKit sur Mac, WebView2 sur Windows : le premier, plus ancien, décide.
    target: ["safari16", "chrome120"],
    sourcemap: false,
    chunkSizeWarningLimit: 1500,
  },
  test: {
    environment: "jsdom",
    include: ["src/**/*.test.{ts,tsx}"],
    restoreMocks: true,
    setupFiles: ["src/lib/jsdom.ts"],
  },
}));
