import { on } from "../platform";
import { away } from "./computer";
import { locale } from "../language";

const list = new Intl.ListFormat(locale(), { type: "conjunction" });
const ordinals = new Intl.PluralRules("en-US", { type: "ordinal" });
const suffixes: Partial<Record<Intl.LDMLPluralRule, string>> = {
  one: "st",
  two: "nd",
  few: "rd",
};
const ordinal = (day: number) => `${day}${suffixes[ordinals.select(day)] ?? "th"}`;

export const routines = {
  add: "Schedule a task",
  program: "Schedule",
  empty: "No scheduled tasks",
  emptyBody: `Give an agent a recurring request: the server runs it at the set time, even when your ${on("Mac", "PC")} is ${away}.`,
  loading: "Loading tasks",
  offline: "Tasks will appear as soon as the server responds again.",
  outdated: "Update the agent to schedule tasks",
  switch: (name: string) => `Turn on the task ${name}`,
  off: "off",
  over: "no upcoming run",
  next: (when: string) => `next run ${when}`,
  home: "Home folder",

  days: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"],
  everyDay: (at: string) => `every day at ${at}`,
  workDays: (at: string) => `Monday to Friday at ${at}`,
  weekly: (days: string[], at: string) => `every ${list.format(days)} at ${at}`,
  monthly: (day: number, at: string) => `on the ${ordinal(day)} of the month at ${at}`,
  once: (when: string) => `once ${when}`,
  dated: (date: string, at: string) => `on ${date} at ${at}`,
  today: (at: string) => `today at ${at}`,
  tomorrow: (at: string) => `tomorrow at ${at}`,
  yesterday: (at: string) => `yesterday at ${at}`,
  zone: (zone: string) => `${zone} time zone`,
  unavailable: "unavailable",

  outcome: {
    running: "Running",
    waiting: "Needs your answer",
    done: "Done",
    failed: "Failed",
    limited: "Account limit reached, the request will run again when it’s back",
    skipped: "Missed run",
  },
  reasons: {
    server_off: "the server was off",
    still_running: "the previous run was still going",
    agent_restarted: "the agent restarted during the launch",
    session_closed: "the session was closed before the end",
    session_interrupted: "the session was interrupted",
    tool_closed: "the tool closed before the end",
    tool_too_old: "the tool is too old",
    send_failed: "the request couldn’t be sent",
    stopped: "the tool was stopped by hand",
    not_sent: "the tool received nothing",
    tool_error: "the turn ended with an error",
    tool_not_installed: "the tool isn’t installed",
    tool_updating: "the tool was being updated",
    account_not_found: "the account was removed",
    folder_not_found: "the folder no longer exists",
    branch_in_use: "the copy’s branch is open elsewhere",
  } as Record<string, string>,
  unknownReason: (code: string) => `unspecified cause, code ${code}`,

  runs: "Latest runs",
  noRuns: "No runs yet",
  openSession: "Open the session",
  runNow: "Run now",
  edit: "Edit",
  remove: "Delete",
  back: "All tasks",
  request: "Request",
  removeTitle: (name: string) => `Delete “${name}”?`,
  removeBody:
    "The task and its list of runs disappear. The sessions it opened and its working copy stay on the server.",
  gone: "This task no longer exists",

  form: {
    title: "Schedule a task",
    editTitle: "Edit task",
    name: "Name",
    nameMissing: "Give this task a name",
    text: "Ask",
    textMissing: "Write the request to send",
    tool: "To",
    project: "In",
    where: "Work",
    here: "In the folder",
    copy: "In a copy",
    copyHint: "Always the same copy, with its branch. Your files aren’t touched.",
    rhythm: "When",
    rhythms: { once: "Once", weekly: "On certain days", monthly: "Every month" },
    days: "Days",
    daysMissing: "Choose at least one day",
    date: "Date",
    time: "Time",
    timeMissing: "Enter a time",
    monthDay: "Day of the month",
    shortMonth: "In shorter months, it runs on the last day.",
    preview: (when: string) => `Next run ${when}`,
    past: "This time has passed",
    noPreview: "Next run unavailable",
    otherZone: (old: string, device: string) =>
      `This task follows the ${old} time zone. When you save, its times will be those of this device, ${device}.`,
    permissions:
      "As in a regular session, the tool’s permission requests will wait for your answer.",
    submit: "Schedule",
    save: "Save",
  },

  failures: {
    invalid_tool: {
      what: "This tool can’t be scheduled",
      fix: "Choose Claude Code or Codex.",
    },
    invalid_timezone: {
      what: "The server doesn’t know this time zone",
      fix: "Check the time zone set on this device.",
    },
    invalid_days: { what: "No day chosen", fix: "Choose at least one day." },
    invalid_time: { what: "This time can’t be read", fix: "Enter a time." },
    invalid_day: { what: "This day doesn’t exist", fix: "Choose another day." },
    time_passed: {
      what: "This time has passed",
      fix: "Edit the task and choose a time in the future.",
    },
    too_many_routines: {
      what: "Fifty tasks at most",
      fix: "Delete one before scheduling another.",
    },
    routine_not_found: {
      what: "This task no longer exists",
      fix: "It was deleted, maybe from another device.",
    },
    still_running: {
      what: "The previous run is still going",
      fix: "Wait until it finishes, or answer it in its session.",
    },
    invalid_name: {
      what: "This name can’t be used",
      fix: "Write a name of 80 characters at most.",
    },
    invalid_request_text: {
      what: "This request can’t be sent",
      fix: "It’s empty or too long.",
    },
  },
};
