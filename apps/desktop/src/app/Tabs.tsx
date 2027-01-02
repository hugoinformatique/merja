import { X } from "@phosphor-icons/react";
import { useEffect, useRef, type KeyboardEvent } from "react";
import { KindIcon } from "@/features/tools/icons";
import type { Names } from "@/features/projects/trees";
import type { Project, Session } from "@/lib/api";
import { next, previous } from "@/lib/language";
import { t } from "@/lib/text";
import { Drop } from "@/ui/Water";
import { homeOf, isVisitor, labelOf } from "./layout";
import css from "./shell.module.css";

const text = t.shell.session;

export function Tabs({
  sessions,
  projects,
  names,
  current,
  onSelect,
  onClose,
}: {
  sessions: Session[];
  projects: Project[];
  names: Names;
  current: string | undefined;
  onSelect: (id: string) => void;
  onClose: (id: string) => void;
}) {
  const list = useRef<HTMLDivElement>(null);
  const reachable = current ?? sessions[0]?.id;
  const move = (event: KeyboardEvent) => {
    const step = { [next()]: 1, [previous()]: -1 }[event.key];
    if (!step) return;
    const tabs = [...(list.current?.querySelectorAll<HTMLElement>("[role=tab]") ?? [])];
    const at = tabs.indexOf(document.activeElement as HTMLElement);
    if (at < 0) return;
    event.preventDefault();
    tabs[(at + step + tabs.length) % tabs.length]?.focus();
  };
  const count = sessions.length;
  useEffect(() => {
    list.current
      ?.querySelector("[data-selected]")
      ?.scrollIntoView({ inline: "nearest", block: "nearest" });
  }, [current, count]);
  if (!count) return null;
  return (
    <div className={`glass ${css.tabs}`}>
      <div
        ref={list}
        className={css.track}
        role="tablist"
        aria-label={text.tabs}
        onKeyDown={move}
        data-tauri-drag-region
      >
        <Drop selector="[data-selected]" />
        {sessions.map((session) => {
          const place = names.session(session) ?? homeOf(session, projects)?.name;
          // Le nom de l'agent reconnu, quand l'onglet ne le dit pas déjà.
          const agent = isVisitor(session) ? session.agent?.name : undefined;
          const detail = [agent !== labelOf(session) && agent, place].filter(Boolean);
          return (
            <div
              key={session.id}
              className={css.tab}
              role="presentation"
              data-selected={session.id === current || undefined}
              onAuxClick={(event) => event.button === 1 && onClose(session.id)}
            >
              <button
                type="button"
                role="tab"
                aria-selected={session.id === current}
                tabIndex={session.id === reachable ? 0 : -1}
                onClick={() => onSelect(session.id)}
                onKeyDown={(event) => event.key === "Delete" && onClose(session.id)}
              >
                <KindIcon of={session} size={15} />
                <span className={css.name} dir="auto">
                  {labelOf(session)}
                  {detail.length > 0 && <small>{detail.join(" · ")}</small>}
                </span>
              </button>
              <button
                type="button"
                className={css.close}
                tabIndex={-1}
                aria-label={text.closeTab(labelOf(session))}
                onClick={() => onClose(session.id)}
              >
                <X size={12} weight="bold" aria-hidden="true" />
              </button>
            </div>
          );
        })}
      </div>
    </div>
  );
}
