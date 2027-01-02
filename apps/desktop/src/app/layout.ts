import { useCallback, useState } from "react";
import type { Project, Session, SessionKind } from "@/lib/api";
import { t } from "@/lib/text";
import { locale } from "@/lib/language";

export type View =
  | { kind: "home" }
  | { kind: "session"; id: string }
  | { kind: "project"; id: string }
  /** Modifications à relire, dans le projet ou dans la copie d'une session. */
  | { kind: "review"; project: string; folder?: string; session?: string }
  | { kind: "today" }
  | { kind: "routines" }
  /** Pull requests, ou tickets des mêmes dépôts. */
  | { kind: "pulls"; tab?: "issues" }
  | { kind: "pull"; project: string; number: number }
  | { kind: "issue"; project: string; number: number }
  | { kind: "usage" }
  | { kind: "library" }
  | { kind: "config" }
  | { kind: "services" }
  | { kind: "settings" };

/** Une même session se lit en conversation ou dans son terminal. */
export type Mode = "chat" | "terminal";

/** Outils que Merja pilote lui-même : demande initiale, équipes, routines, tickets. */
export const chats = (kind: SessionKind): kind is "claude" | "codex" =>
  kind === "claude" || kind === "codex";

/** Outils du catalogue dont un agent récent sait lire la conversation. */
export const readsAssistant = (assistant: string | null | undefined) =>
  assistant === "vibe" || assistant === "gemini";

/** Outil qui tient le terminal, ou celui pour lequel la session a été ouverte. */
export const toolOf = (session: Session): string | undefined =>
  session.agent?.tool ??
  (session.kind === "shell" ? undefined : (session.assistant ?? session.kind));

/**
 * Agent que Merja n'a pas lancé : dans un terminal, ou là où l'outil de la session a été quitté,
 * fût-ce le même.
 */
export const isVisitor = (session: Session): boolean =>
  session.agent != null &&
  (session.tool_left === true || session.agent.tool !== (session.assistant ?? session.kind));

/** Nom de l'outil d'une session. */
export const talkerName = (session: Session): string =>
  session.agent?.name ??
  (session.kind === "assistant" ? session.name : t.shell.session.kinds[session.kind]);

export type Talk = NonNullable<Session["agent"]>["chat"];

/**
 * Peut-on lire cette session en conversation ? `null` : la question ne se pose pas, et aucun bouton
 * ne la pose. `assistants` : l'agent sait lire les conversations de Vibe et de Gemini.
 */
export function talkOf(session: Session, assistants: boolean): Talk | null {
  const { agent, kind, assistant } = session;
  const own = chats(kind) || (kind === "assistant" && readsAssistant(assistant) && assistants);
  if (!agent) return own ? "available" : null;
  return agent.chat;
}

export interface Layout {
  /** Sessions ouvertes en onglets. Fermer un onglet laisse la session vivre sur le serveur. */
  tabs: string[];
  view: View;
  sidebar: boolean;
  inspector: boolean;
  /** Dernier mode choisi : celui des prochaines sessions. */
  mode: Mode;
  /** Mode des sessions déjà ouvertes, quand il a été choisi. */
  modes: Record<string, Mode>;
  /** Autres projets dépliés dans la barre latérale. Absent tant que rien n'a été choisi. */
  others?: boolean;
}

const INITIAL: Layout = {
  tabs: [],
  view: { kind: "home" },
  sidebar: true,
  inspector: true,
  mode: "chat",
  modes: {},
};

function load(server: string): Layout {
  try {
    const saved: unknown = JSON.parse(localStorage.getItem(`merja:layout:${server}`) ?? "null");
    return saved ? { ...INITIAL, ...saved } : INITIAL;
  } catch {
    return INITIAL;
  }
}

export function useLayout(server: string) {
  const [layout, setLayout] = useState(() => load(server));
  const change = useCallback(
    (next: (layout: Layout) => Layout) => {
      setLayout((current) => {
        const value = next(current);
        localStorage.setItem(`merja:layout:${server}`, JSON.stringify(value));
        return value;
      });
    },
    [server],
  );
  return [layout, change] as const;
}

/** Prépare l'écran d'un serveur qui n'est pas affiché : il s'ouvrira sur `view`. */
export function reveal(server: string, view: View, mode?: Mode | null): void {
  let layout = show(load(server), view);
  if (mode && view.kind === "session") layout = inMode(layout, view.id, mode);
  localStorage.setItem(`merja:layout:${server}`, JSON.stringify(layout));
}

export function show(layout: Layout, view: View): Layout {
  const tabs =
    view.kind === "session" && !layout.tabs.includes(view.id)
      ? [...layout.tabs, view.id]
      : layout.tabs;
  return { ...layout, tabs, view };
}

/** Ferme un onglet et montre son voisin, ou l'accueil s'il n'y en a plus. */
export function closeTab(layout: Layout, id: string): Layout {
  const at = layout.tabs.indexOf(id);
  const tabs = layout.tabs.filter((tab) => tab !== id);
  if (layout.view.kind !== "session" || layout.view.id !== id) return { ...layout, tabs };
  const next = tabs[Math.min(at, tabs.length - 1)];
  return { ...layout, tabs, view: next ? { kind: "session", id: next } : { kind: "home" } };
}

/** Un terminal simple s'ouvre en terminal tant qu'on n'a rien choisi pour lui. */
export function modeOf(layout: Layout, session: Session, assistants: boolean): Mode {
  if (talkOf(session, assistants) !== "available") return "terminal";
  return layout.modes[session.id] ?? (session.kind === "shell" ? "terminal" : layout.mode);
}

/** Montre la session en chat, sans changer le mode des prochaines. */
export function inChat(layout: Layout, id: string): Layout {
  return inMode(layout, id, "chat");
}

/** Choix gardés, onglet fermé ou non. Au-delà, les plus anciens s'oublient. */
export const KEPT_MODES = 200;

export function inMode(layout: Layout, id: string, mode: Mode): Layout {
  const others = Object.entries(layout.modes).filter(([known]) => known !== id);
  const kept = [...others, [id, mode] as [string, Mode]].slice(-KEPT_MODES);
  return { ...layout, modes: Object.fromEntries(kept) };
}

/** Choix de l'utilisateur. Celui d'un terminal simple ne vaut que pour lui. */
export function setMode(layout: Layout, session: Pick<Session, "id" | "kind">, mode: Mode): Layout {
  const next = inMode(layout, session.id, mode);
  return session.kind === "shell" ? next : { ...next, mode };
}

/** Onglet voisin, en boucle. */
export function stepTab(layout: Layout, step: 1 | -1): Layout {
  const { tabs, view } = layout;
  if (tabs.length === 0) return layout;
  const at = view.kind === "session" ? tabs.indexOf(view.id) : step === 1 ? -1 : 0;
  const id = tabs[(at + step + tabs.length) % tabs.length];
  return id ? show(layout, { kind: "session", id }) : layout;
}

/**
 * Ce que la session est en train de faire, sinon son nom. Un terminal qui porte encore le nom donné
 * d'office prend celui de l'agent qui y tourne.
 */
export function labelOf(session: Session): string {
  if (session.title) return session.title;
  const plain = isVisitor(session) && /^Terminal( \d+)?$/.test(session.name);
  return plain ? (session.agent?.name ?? session.name) : session.name;
}

/** Projet qui contient un dossier : le plus profond l'emporte. */
export function projectOf(path: string, projects: Project[] | undefined): Project | undefined {
  return projects
    ?.filter((project) => path === project.path || path.startsWith(`${project.path}/`))
    .sort((left, right) => right.path.length - left.path.length)[0];
}

/** Projet d'une session. Une copie de travail est rangée ailleurs, mais compte pour son projet. */
export function homeOf(
  session: Pick<Session, "cwd" | "project_path">,
  projects: Project[] | undefined,
): Project | undefined {
  const source = session.project_path ? projectOf(session.project_path, projects) : undefined;
  return source ?? projectOf(session.cwd, projects);
}

export interface Shelves {
  /** Une session y est ouverte, copies comprises, ou une app y tourne. */
  active: Project[];
  others: Project[];
}

/**
 * Sépare les projets qui servent des autres. Chaque liste est alphabétique : une ligne ne change pas
 * de place chaque fois qu'un agent se met au travail ou s'arrête.
 */
export function shelve(projects: Project[], used: (id: string) => boolean): Shelves {
  const sorted = [...projects].sort((a, b) =>
    a.name.localeCompare(b.name, locale(), { numeric: true }),
  );
  return {
    active: sorted.filter(({ id }) => used(id)),
    others: sorted.filter(({ id }) => !used(id)),
  };
}

export interface Family {
  session: Session;
  /** Les agents qu'elle dirige. */
  team: Session[];
}

/** Chaque session avec son équipe. Un agent dont la tête est fermée ou ailleurs se lit seul. */
export function families(sessions: Session[]): Family[] {
  const known = new Set(sessions.map((session) => session.id));
  return sessions
    .filter(({ lead }) => !lead || !known.has(lead))
    .map((session) => ({ session, team: sessions.filter(({ lead }) => lead === session.id) }));
}

/** Une sortie récente vaut activité. L'agent relève l'activité toutes les quelques secondes. */
export function isActive(session: Session, now = Date.now()): boolean {
  return (
    session.state === "running" &&
    session.last_activity_ms != null &&
    now - session.last_activity_ms < 12_000
  );
}

/** Une question, une autorisation ou un changement de sujet attend l'utilisateur. */
export const asksYou = (session: Session): boolean =>
  session.waiting === true || session.topic === true;

/**
 * Au repos avec une attente : Merja lui écrira, elle n'a pas fini. Une réponse ou une limite à
 * régler passe avant. Sans nouvelle de l'outil (`working` absent), une sortie récente vaut travail.
 */
export function resumesAlone(session: Session, now = Date.now()): boolean {
  if (session.state !== "running" || !session.waits) return false;
  if (asksYou(session) || session.limited) return false;
  return !(session.working ?? isActive(session, now));
}
