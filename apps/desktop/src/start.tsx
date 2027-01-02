import { DirectionProvider } from "@base-ui/react/direction-provider";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { App } from "./app/App";
import { Caption } from "./app/Caption";
import { Panel } from "./features/panel/Panel";
import { watchPanel } from "./features/panel/shown";
import { rtl } from "./lib/language";
import { WINDOWS } from "./lib/platform";
import { listen } from "./lib/server";

// La même page sert les deux fenêtres : le nom de la fenêtre dit laquelle montrer.
const panel = __BRIDGE__
  ? new URLSearchParams(location.search).get("window") === "panel"
  : getCurrentWindow().label === "panel";

/** Affiche l’app. La langue est déjà réglée : ce module et les siens lisent leurs textes en se chargeant. */
export function start(root: HTMLElement): void {
  void listen();
  if (panel) {
    document.documentElement.dataset.window = "panel";
    watchPanel();
  }
  if (WINDOWS) document.documentElement.dataset.system = "windows";
  createRoot(root).render(
    <StrictMode>
      <DirectionProvider direction={rtl() ? "rtl" : "ltr"}>
        {panel ? <Panel /> : <App />}
        {WINDOWS && !panel && <Caption />}
      </DirectionProvider>
    </StrictMode>,
  );
}
