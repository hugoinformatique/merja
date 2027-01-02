import { locale } from "../language";

const list = new Intl.ListFormat(locale(), { type: "conjunction" });
/** Au-delà, le brouillon nomme le nombre plutôt que chaque fichier. */
const NAMED = 8;

export const points = {
  title: "Rewind",
  intro:
    "Merja keeps the state of your files before each request. Rewinding changes your files, not the conversation.",
  loading: "Reading saved states",
  offline: "Merja will read the saved states again as soon as the server is back.",
  empty: "No saved state yet. Merja saves one with each request sent.",
  before: "Rewind to before this request",
  beforeRestore: "Before a rewind",
  unnamed: "Request text unavailable",
  access: {
    no_repository: {
      title: "This folder has no Git repository",
      body: "Rewinding needs a Git repository with at least one commit.",
    },
    too_large: {
      title: "This repository is too big",
      body: "It has too many untracked files to save their state with each request. Add what doesn’t need tracking to the “.gitignore” file.",
    },
    unsupported: {
      title: "This session doesn’t save states",
      body: "Only Claude Code and Codex sessions do.",
    },
  },

  detailTitle: "Rewind to before this request",
  undoTitle: "Undo a rewind",
  reading: "Comparing files",
  changes: (count: number) => (count === 1 ? "1 file will change" : `${count} files will change`),
  signs: "Lines marked + come back into your files, lines marked − are taken out.",
  same: "Your files are already in this state.",
  noPreview: "Preview unavailable",
  cut: (shown: number, total: number) => `${shown} of ${total} files shown.`,
  kept: "Too large to have been saved, these files stay as they are",
  commits: (count: number) =>
    count === 1
      ? "1 commit made since stays in the history."
      : `${count} commits made since stay in the history.`,
  commitsUnknown: "Number of commits made since: unavailable.",
  shared: (names: string[]) =>
    names.length === 1
      ? `${list.format(names)} is working in the same folder. Its changes since this request will be undone too.`
      : `${list.format(names)} are working in the same folder. Their changes since this request will be undone too.`,
  otherSession: "Another session",
  quoted: (words: string) => `“${words}”`,
  conversation: "The conversation doesn’t rewind: the agent remembers what it did.",
  back: "See all states",
  confirm: "Restore this state",

  done: (count: number) =>
    count === 1
      ? "1 file is back to its previous state."
      : `${count} files are back to their previous state.`,
  drafted:
    "A message to warn the agent is waiting in the conversation’s message field. It’s only sent if you send it.",
  undo: "Undo this rewind",
  undone: (count: number) =>
    count === 1
      ? "The rewind is undone, 1 file is back as it was."
      : `The rewind is undone, ${count} files are back as they were.`,
  draft: (files: string[], total: number) =>
    total <= NAMED && files.length === total
      ? `The files are back to their previous state: ${files.join(", ")}. Reread them before continuing.`
      : `The files are back to their previous state: ${total} files changed. Reread the ones you rely on before continuing.`,

  busy: {
    title: "A session is working in this folder",
    body: "Wait until it’s done, or answer its question, then try again.",
  },
  noRepositoryTitle: "This folder no longer has a Git repository",
};

export const pointFailures = {
  restore_blocked: {
    what: "The rewind is blocked",
    fix: "A file Merja doesn’t save is where a file to restore should go. Move it, then try again.",
  },
  restore_failed: {
    what: "The rewind couldn’t be done",
    fix: "The technical details say what state your files are in. Check them before continuing.",
  },
  point_not_found: {
    what: "This state is no longer saved",
    fix: "Go back to the list and choose another one.",
  },
  points_unsupported: {
    what: "This session doesn’t save states",
    fix: "Only Claude Code and Codex sessions do.",
  },
  points_too_large: {
    what: "This repository is too big",
    fix: "Add what doesn’t need tracking to the “.gitignore” file, then try again.",
  },
};
