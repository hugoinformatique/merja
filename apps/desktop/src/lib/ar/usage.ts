export const usage = {
  title: "Usage",
  loading: "Loading usage",
  offlineStale: "These figures date from the last connection to the server.",
  offlineEmpty: "Usage will appear as soon as the server responds again.",
  indexing: "Reading the history",
  indexingBody: "The figures are partial and fill in on their own.",
  noAccounts: "No accounts to track",
  noAccountsBody: "Install Claude Code or Codex on the server to see their usage.",

  quota: {
    short: { 300: "5 h", 10080: "7 d" },
    spans: { 300: "5-hour", 10080: "7-day" },
    used: (share: string, span: string, when: string | undefined) =>
      `${share} of the ${span} limit used${when ? `, resets ${when}` : ""}`,
    renewed: (span: string) => `${span} window reset`,
    unknown: (span: string) => `${span} window, limits not known yet`,
    reached: (when: string | undefined) => (when ? `Limit reached, back ${when}` : "Limit reached"),
    reachedShort: (when: string | undefined) => (when ? `Limit, back ${when}` : "Limit reached"),
    change: (account: string) => `Account ${account}, switch account`,
    seeUsage: "See usage",
    main: "Main",
    advised: "recommended",
    rest: (share: string) => `${share} left`,
    restUnknown: "unknown",
    /** « until at 18:40 » ne se dit pas. */
    renews: (when: string) => `until ${when.replace(/^at /, "")}`,
    renewedShort: "reset",
    expiring: (span: string, minutes: number, rest: string) => {
      const hours = Math.floor(minutes / 60);
      const left =
        minutes < 60
          ? `${minutes} min`
          : hours < 24
            ? `${hours} h ${String(minutes % 60).padStart(2, "0")}`
            : `${Math.floor(hours / 24)} d ${hours % 24} h`;
      return `Recommended: on the ${span} limit, ${rest} would be lost in ${left}`;
    },
    room: (rest: string) => `Recommended: the most headroom, ${rest} left`,
    least: (rest: string) => `Recommended as the best remaining option: ${rest} left`,
    noLimits: "Recommended: the others have almost no headroom left",
    others: "Recommended: the other accounts are at their limit",
    blocked: (when: string | undefined) =>
      when
        ? `All your accounts are at their limit, this one is back ${when}`
        : "All your accounts are at their limit",
  },

  limits: "Your subscription limits",
  plan: (plan: string) => `${plan} plan`,
  window: (minutes: number) => {
    if (minutes % 1440 === 0) return `${minutes / 1440}-day window`;
    if (minutes % 60 === 0) return `${minutes / 60}-hour window`;
    return `${minutes}-minute window`;
  },
  used: "used",
  meter: (account: string, window: string) => `${account}, ${window.toLowerCase()}`,
  near: "Close to the limit",
  critical: "Limit almost reached",
  reached: "Limit reached",
  resets: (when: string) => `Resets ${when}`,
  resetUnknown: "Reset time unknown",
  renewed: "Reset",
  renewedBody: "The window has reset since the last reading.",
  missingWindow: "No current reading for this window.",
  limitsMissing: "Limits unavailable",
  limitsWhy: {
    claude: "They appear after a first reply from Claude Code started from Merja.",
    codex: "They appear after a Codex session.",
  },
  observed: (since: string) => `Read ${since}`,

  savings: {
    title: "Use fewer tokens",
    cached:
      "of what your agents reread comes from the cache, at a reduced price. With each reply, an agent rereads the whole conversation. It’s counted in tokens, which are pieces of words.",
    restore: "Restore",
    restored: (name: string) => `${name} is removed. Your next sessions will benefit.`,
    calm: "Nothing to fix: your settings let the cache do its work.",
    where: (name: string, path: string) => `The ${name} setting, in ${path}, will be removed.`,
    byHand: (name: string, path: string, line: number | undefined) =>
      `Remove ${name} by hand, in ${path}${line ? `, line ${line}` : ""}.`,
    settings: {
      cache_off: {
        title: "The cache is off",
        body: "Your agents reread everything at full price.",
      },
      cache_short: {
        title: "The cache expires after 5 minutes",
        body: "By default, Claude Code picks the duration suited to your account.",
      },
      tools_upfront: {
        title: "All your MCP tools are described in every message",
        body: "By default, Claude Code only loads them when needed.",
      },
      compaction_off: {
        title: "Long conversations are no longer summarized",
        body: "By default, Claude Code summarizes them before they overflow.",
      },
      long_instructions: { title: "", body: "" },
    },
    habits: {
      long: {
        title: "Your conversations are long",
        body: (average: string) =>
          `Each reply rereads ${average} tokens on average. For a new topic, open a new conversation. To continue the same one, type /compact: the agent keeps a summary.`,
      },
      pauses: {
        title: "Long pauses make it reread everything",
        body: (times: number, tokens: string) =>
          `${times} ${times === 1 ? "return" : "returns"} after a pause reread ${tokens} tokens without the cache. It expires after about an hour without a message with a subscription, 5 minutes with an API key. Type /compact before you step away.`,
      },
      switches: {
        title: "Switching models midway makes it reread everything",
        body: (times: number, tokens: string) =>
          `${times} ${times === 1 ? "switch" : "switches"} reread ${tokens} tokens without the cache. Choose the model at the start of the conversation.`,
      },
    },
    instructions: {
      user: "Your general instructions are long",
      project: (name: string) => `The instructions for ${name} are long`,
      body: (lines: number) =>
        `They are ${lines} lines long, reread in every conversation. Claude Code recommends keeping them under 200.`,
      ask: "Ask Claude",
      draft: (path: string) =>
        `The file ${path} is over 200 lines and you reread it in every conversation. Suggest a shorter version that keeps all the useful rules, and show me what you remove before changing the file.`,
    },
  },

  daily: "Tokens per day",
  period: "Period",
  days: (count: number) => `${count} days`,
  total: (total: string, days: number) => `${total} tokens over ${days} days`,
  empty: (days: number) => `No tokens recorded over ${days} days`,
  emptyBody: "Tokens appear after a first reply from Claude Code or Codex.",
  chart: "Tokens per day, left and right arrows to move through the days",
  dayNone: "no data",
  dayTotal: (total: string) => `${total} tokens`,
  breakdown: "Breakdown by account",
  account: "Account",
  allAccounts: "All accounts",
  input: "Input",
  output: "Output",
  cacheRead: "Cache read",
  cacheWrite: "Cache write",
  sum: "Total",
  noData: "unavailable",

  projects: "By project",
  outside: "Outside projects",
  lessThanOne: "less than 1%",

  sessions: "Current sessions",
  noSessions: "No agent session running",
  unnamed: "Untitled session",
  context: "Context used",
  contextMeter: (name: string) => `Context used by ${name}`,
  contextHigh: "Context almost full",
  model: "Model",
  tokens: "Tokens",
  cost: "Value at API rates",
  costIncluded: "Included if you have a subscription",
};
