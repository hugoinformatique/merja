import { locale } from "../language";

const list = new Intl.ListFormat(locale(), { type: "conjunction" });

export const issues = {
  tab: "Issues",
  tabs: "What this page shows",
  loading: "Reading GitHub",
  offline: "Merja will read GitHub again as soon as the server is back.",
  all: "All issues",
  verdict: {
    mine: (count: number) =>
      count === 1 ? "1 issue is assigned to you" : `${count} issues are assigned to you`,
    open: (count: number) => (count === 1 ? "1 open issue" : `${count} open issues`),
    none: "No open issues",
    body: "An issue describes a problem or a request. You can assign it to an agent.",
  },
  groups: { mine: "Assigned to you", others: "Others" },
  noneTitle: "No project is connected to GitHub",
  noneBody: "Issues appear here for projects whose remote repository is on github.com.",
  by: (number: number, author: string, when: string | undefined, where: string | undefined) =>
    [`#${number} by ${author}`, when, where].filter(Boolean).join(", "),
  taken: "A session is on it",
  proposed: (number: number) => `Pull request #${number} open`,
  more: (shown: number, open: number, name: string) =>
    `${name} has ${open} open issues. Merja shows the ${shown} most recently updated.`,
  hidden: (names: string[]) =>
    `GitHub doesn’t show the issues of ${list.format(names)}. They’re turned off on that repository, or this account doesn’t have access.`,

  opened: (number: number, project: string, when: string | undefined) =>
    [`Issue #${number}`, project, when && `opened ${when}`].filter(Boolean).join(", "),
  author: (name: string) => `Written by ${name}`,
  labels: (names: string[]) => `Labels: ${list.format(names)}`,
  assignees: (names: string[]) => `Assigned to ${list.format(names)}`,
  pull: (number: number) => `View pull request #${number}`,
  closed: "This issue is closed.",
  github: "View on GitHub",
  description: "Description",
  noDescription: "No description",
  discussion: "Discussion",
  cut: "The oldest comments are missing. You can read them on GitHub.",
  gone: "a deleted account",

  openSession: "Open the session",
  give: "Assign to an agent",
  dialog: {
    title: "Assign this issue to an agent",
    what: "Merja opens a session in a copy of the project, on its own branch. The agent fixes, checks, then opens a pull request, with the instruction not to merge it.",
    strangers: "Anyone can write an issue. Read it again before assigning it.",
    tool: "Tool",
    account: "Account",
    advised: (name: string) => `${name}, recommended`,
    note: "Your instructions, optional",
    hint: "For example: start by writing a test that shows the problem",
    none: "Install and sign in to Claude Code or Codex to assign an issue.",
    confirm: "Assign the issue",
  },
};

export const issueFailures = {
  issue_not_found: {
    what: "GitHub doesn’t show this issue",
    fix: "It may have been deleted or transferred. Go back to the list.",
  },
  issue_in_progress: {
    what: "A session is already working on this issue",
    fix: "Open it, or end it before starting another one.",
  },
};
