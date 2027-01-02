import { plural } from "./plural";

export const today = {
  previous: "Previous day",
  next: "Next day",
  loading: "Reading the day",
  offline: "The summary will appear as soon as the server responds again.",
  outdated: "Update the agent to read the daily summary",
  empty: "Nothing that day",
  emptyBody: "No conversations, no commits and no scheduled tasks.",
  states: {
    working: "working",
    waiting: "needs your answer",
    limited: "limit reached",
    done: "done",
    resumes: "will resume by itself",
  },
  asked: "Request",
  answered: "Reply",
  unnamed: "Untitled conversation",
  commits: "Commits",
  moreCommits: (count: number) => plural(count, "other commit", "other commits"),
  elsewhere: "Outside projects",
  routines: "Scheduled tasks",
  usage: "Usage",
  unknownAccount: "Removed account",
  failures: {
    conversation_not_found: {
      what: "This conversation can’t be found",
      fix: "Its log was deleted from the server.",
    },
    folder_missing: {
      what: "This conversation’s folder no longer exists",
      fix: "Without it, the tool can’t resume it.",
    },
  },
};
