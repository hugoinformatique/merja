import { plural } from "./plural";

const files = (count: number) => plural(count, "file", "files");

export const review = {
  open: "Review and commit",
  copy: (branch: string) => `Review the copy ${branch}`,
  title: "Review before committing",
  loading: "Reading changes",
  backTo: (name: string) => `Back to ${name}`,
  where: (project: string) => `In ${project}, on branch`,
  detached: (project: string) => `In ${project}, no branch`,
  again: "Reload files",
  working: "The agent is still working",
  workingBody: "Its next changes will only appear here after you reload.",
  unfinished: "A merge needs to be finished",
  unfinishedBody: "Finish it in the terminal, or ask the agent to. You can then commit from here.",
  clean: "Everything is committed",
  cleanBody: "Your next changes will appear here.",
  files,
  chosen: (count: number, total: number) =>
    count === total ? files(total) : `${count} of ${files(total)}`,
  all: "Select all files",
  choose: (path: string) => `Commit ${path}`,
  unfold: "Expand all",
  fold: "Collapse all",
  from: (path: string) => `Before: ${path}`,
  cut: "The list is too long to show in full. You can review the rest after this first commit.",
  tooBig: "Too long to show here. Open it on the server.",
  noPreview: "No text to show: the file is empty, binary or just renamed.",
  fix: "Ask for a fix",
  fixDraft: (path: string) => `In ${path}: `,
  message: "Commit message",
  example: "What these changes do",
  save: (count: number) => `Commit ${files(count)}`,
  local: "The commit stays on the server. Nothing is sent to GitHub.",
  saved: (hash: string) => `Saved in commit ${hash}`,
  askFix: "Ask the agent",
  refusedDraft: (reason: string) =>
    `The project’s checks rejected the commit. Fix what’s blocking it, without committing:\n\n${reason}`,
};
