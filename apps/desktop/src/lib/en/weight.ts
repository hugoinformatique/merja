import { plural } from "./plural";

export const weight = {
  title: "At the start of a session",
  tool: "Tool and account",
  about:
    "Instructions, skills and MCP servers are reread with every message. Measure what they weigh in this project, without spending anything.",
  measure: "Measure",
  again: "Measure again",
  measuring: "Measuring",
  needsSession: (tool: string) =>
    `${tool} only reports its starting size after a session in this project.`,
  changed: "Something was turned off or on since the measurement.",
  measured: (tokens: string) => `${tokens} tokens before any work`,
  estimated: (tokens: string) => `About ${tokens} tokens before any work`,
  first: (tokens: string, when: string) =>
    `Last session: ${tokens} tokens on its first reply, ${when}`,
  date: (when: string) => `Measured ${when}`,
  kinds: {
    system: "Tool instructions",
    tools: "Built-in tools",
    instructions: "Your instructions",
    skills: "Skills",
    mcp: "MCP servers",
    other: "Not itemized",
  },
  about_amount: (tokens: string) => `about ${tokens}`,
  unknown: "unknown",
  sources: { measured: "measured", estimated: "estimated" },
  count: (count: number) => plural(count, "item", "items"),
  cutCount: (count: number) => plural(count, "turned off", "turned off"),
  neverUsed: (name: string, sessions: number, tokens: string) =>
    `“${name}” wasn’t used in any of the last ${sessions} sessions: ${tokens} tokens at every start.`,
  cut: "Turn off here",
  used: (used: number, sessions: number) =>
    used === 0
      ? `Never used in ${plural(sessions, "session", "sessions")}`
      : `Used in ${used} of ${plural(sessions, "session", "sessions")}`,
  duplicate: "Present in two folders",
  off: "Turned off for this project",
  load: (name: string) => `Load ${name} in this project`,
  more: (count: number) => `Show ${count} more`,
  scope:
    "Turning something off applies to this project’s next sessions opened with Merja. Your settings don’t change.",
};

export const weightFailures = {
  cannot_cut: {
    what: "This item can’t be turned off",
    fix: "This project’s tool always loads it.",
  },
};
