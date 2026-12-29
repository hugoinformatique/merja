import { CopySimple, Minus, Square, X } from "@phosphor-icons/react";
import { useEffect, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { t } from "@/lib/text";
import { transport } from "@/lib/transport";
import css from "./caption.module.css";

const text = t.shell.frame;
const gesture = (name: "minimize" | "maximize" | "close") =>
  void transport().then((app) => app.shell?.("window_gesture", { gesture: name }));

/**
 * Les boutons de la fenêtre sur Windows, à leur place habituelle. Hors du parcours clavier, comme ceux du
 * système : Alt+F4 et les raccourcis de Windows font la même chose.
 */
export function Caption() {
  const [maximized, setMaximized] = useState(false);
  useEffect(() => {
    let stop: (() => void) | undefined;
    let gone = false;
    void transport().then((app) => {
      if (gone) return;
      // La fenêtre attend sa page pour se montrer : Windows afficherait sinon un rectangle blanc.
      void app.shell?.("window_ready");
      stop = app.onEvent((event) => {
        if (event.type === "window") setMaximized(event.maximized);
      });
    });
    return () => {
      gone = true;
      stop?.();
    };
  }, []);
  const button = (name: "minimize" | "maximize" | "close", label: string, icon: ReactNode) => (
    <button
      type="button"
      tabIndex={-1}
      aria-label={label}
      title={label}
      data-gesture={name}
      onClick={() => gesture(name)}
    >
      {icon}
    </button>
  );
  // Hors de la page : une fenêtre de dialogue ne doit pas empêcher de réduire ou de fermer Merja.
  return createPortal(
    <div className={css.caption}>
      {button("minimize", text.minimize, <Minus size={14} />)}
      {button(
        "maximize",
        maximized ? text.restore : text.maximize,
        maximized ? <CopySimple size={13} /> : <Square size={12} />,
      )}
      {button("close", text.close, <X size={14} />)}
    </div>,
    document.body,
  );
}
