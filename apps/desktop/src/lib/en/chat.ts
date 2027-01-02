import { plural } from "./plural";

type Action =
  | "command"
  | "read"
  | "edit"
  | "search"
  | "web"
  | "agent"
  | "tasks"
  | "question"
  | "plan"
  | "mcp"
  | "other";

export const chat = {
  thread: "Conversation",
  agentThread: (name: string) => `Subagent conversation: ${name}`,
  earlier: "Show earlier messages",
  loading: "Reading the conversation",
  emptyTitle: (tool: string) => `${tool} is listening`,
  emptyBody: "Describe what you want to do. Type / for its commands.",
  newMessages: "Back to bottom",
  you: "You",
  images: (count: number) => plural(count, "attached image", "attached images"),
  waiting: "Sent, will be read at the next step",
  working: (tool: string) => `${tool} is working`,
  answering: "Waiting for your answer",

  actions: {
    command: "Command",
    read: "Read",
    edit: "Edit",
    search: "Search",
    web: "Web page",
    agent: "Subagent",
    tasks: "Task list",
    question: "Question",
    plan: "Plan",
    mcp: "MCP tool",
    other: "Tool",
  } satisfies Record<Action, string>,
  states: {
    running: "running",
    done: "done",
    failed: "failed",
    denied: "denied",
    stopped: "interrupted",
  },
  reasoning: "Reasoning",
  steps: (count: number) => plural(count, "step", "steps"),
  files: (count: number) => plural(count, "file changed", "files changed"),
  failedSteps: (count: number) => plural(count, "failure", "failures"),
  tasks: (done: number, total: number) => `${done} of ${total}`,
  taskStates: { pending: "to do", active: "in progress", done: "done" },
  truncated: "See the rest in the terminal",
  /** Une image d'un texte, montrée comme un lien. GitHub nomme « image » celles qui n'ont pas de nom. */
  image: (name: string) => (/^(image)?$/i.test(name.trim()) ? "Image" : `Image: ${name.trim()}`),
  noAnswer: "No answer",
  lines: (added: number, removed: number) =>
    `${plural(added, "line added", "lines added")}, ${plural(removed, "line removed", "lines removed")}`,

  notices: {
    command: "Command",
    output: "Command output",
    compacted: "Conversation summarized to free up context",
    interrupted: "Stopped at your request",
    error: "The tool reported an error",
  },

  weight: {
    title: "Conversation size",
    pill: (tokens: string) => `${tokens} tokens per message`,
    warm: (tokens: string) =>
      `This conversation is long: every message makes the agent reread ${tokens} tokens.`,
    cold: (tokens: string) =>
      `The cache expired during the pause: the next message will reread ${tokens} tokens at full price.`,
    clear: {
      title: "Start fresh",
      body: "For a new topic. You can get the old conversation back with /resume.",
    },
    compact: {
      title: "Summarize and continue",
      body: "For the same topic. The agent keeps the essentials.",
    },
    busy: "Available as soon as the agent is done.",
  },
  recap: {
    title: "Recap",
    offer: {
      title: "Carry on in a new session",
      body: "The agent sums up the work, you review it, then a fresh session takes over.",
    },
    writing: "The agent is writing the recap…",
    later: "The agent will write the recap as soon as it’s done.",
    ready: "Recap ready to review",
    review: "Review",
    forget: "Discard the recap",
    failed: "The recap couldn’t be written",
    without: "Prepare without the agent",
    reviewTitle: "Review the recap",
    field: "Recap text",
    byMerja:
      "Recap prepared by Merja from the conversation, without the agent. Complete it if needed.",
    tool: "Open with",
    sentTo: (name: string) => `This text will be sent to ${name}.`,
    limited: "Limit reached on this account",
    spare: (name: string) => `${name} is available.`,
    take: "Choose it",
    folder: "Same folder:",
    untouched: "The old conversation stays as it is.",
    from: (name: string) => `Follow-up to “${name}”`,
    into: (name: string) => `Carried on in “${name}”`,
  },

  proofs: {
    title: "Checks since the last change",
    spoken: (said: string[]) => `Proof of completion: ${said.join(", ")}`,
    run: "Run the checks",
    kinds: {
      tests: { name: "Tests", partly: "Some tests passed" },
      types: { name: "Types", partly: "Some type checks passed" },
      lint: { name: "Lint", partly: "Lint partly passed" },
      build: { name: "Build", partly: "Build partly passed" },
    },
    otherKind: { name: "Check", partly: "Check partly passed" },
    /** Singulier, puis pluriel. */
    states: {
      passed: ["passed", "passed"],
      failed: ["failed", "failed"],
      not_run: ["not run", "not run"],
      unconfirmed: ["unconfirmed", "unconfirmed"],
      running: ["running", "running"],
      stale: ["to rerun", "to rerun"],
    },
    counts: {
      passed: (count: number) => plural(count, "passed", "passed"),
      failed: (count: number) => plural(count, "failed", "failed"),
      skipped: (count: number) => plural(count, "skipped", "skipped"),
    },
    stale: "Code changed since",
    unproven: "Run, but nothing proves its result",
    maybe: "May have been run by a script or a subagent",
    unknown: "Update Merja to read this result",
  },

  topic: {
    title: "This request is about something else",
    open: "Open a new session",
    stay: "Continue here",
    more: "Show all",
    less: "Show less",
  },

  composer: {
    label: (tool: string) => `Message to ${tool}`,
    placeholder: (tool: string) => `Write to ${tool}`,
    send: "Send",
    stop: "Stop",
    commands: "Commands",
    noCommand: "No command by that name",
    inTerminal: "in the terminal",
    blocked: "Answer the question above first",
    offline: "Offline. Your message stays here.",
    attach: "Attach an image",
    images: "Images to send",
    image: (index: number) => `Image ${index}`,
    removeImage: (index: number) => `Remove image ${index}`,
    attachFile: "Attach a file",
    files: "Attachments",
    file: "File",
    sending: "Sending",
    extracted: "Text extracted",
    scanned: "No text to extract, the original is sent",
    removeFile: (name: string) => `Remove ${name}`,
  },

  /** Ce que Merja surveille. Chaque phrase encadre sa cible, seule à pouvoir être coupée. */
  waits: {
    title: "Waiting",
    cancel: "Stop waiting",
    checks: ["Waiting for the checks on PR ", " to finish"] as const,
    port: ["Waiting for port ", " to respond"] as const,
    session: ["Waiting for “", "” to finish"] as const,
    command: ["Waiting for “", "” to finish"] as const,
    unknown: "Waiting for a signal",
    /** « until at 18:40 » ne se dit pas. */
    until: (when: string) => `, until ${when.replace(/^at /, "")}`,
  },
  queue: {
    title: "Up next",
    add: "Add to up next",
    next: (tool: string) => `Sends when ${tool} is done`,
    limit: (at: string | undefined) =>
      at ? `Limit reached, resumes ${at}` : "Limit reached, resumes when the account is back",
    holds: {
      paused: "Up next is paused",
      closed: "Up next is waiting for the session to reopen",
      question: "Up next is waiting for your answer",
      failed: "The last send is uncertain: check the conversation, then resume",
    },
    pause: "Pause",
    resume: "Resume",
    resumed: "Resume the stopped work",
    recap: "Write the recap",
    edit: "Edit",
    sendNow: "Send now",
    remove: "Remove from up next",
    images: (count: number) => plural(count, "image", "images"),
    files: (count: number) => plural(count, "file", "files"),
    attachments: (count: number) => plural(count, "attachment", "attachments"),
    reached: "Account limit reached",
    comeBack: "Resume when the account is back",
    comeBackAt: (at: string) => `Resume ${at}`,
  },

  request: {
    elsewhere: "Handle it in the terminal",
    elsewhereBody: "Merja can’t answer this request from here.",
    inTerminal: "Answer in the terminal",
    position: (at: number, total: number) => `${at} of ${total}`,
    approve: {
      command: "Run this command?",
      read: "Read this file?",
      edit: "Apply this edit?",
      search: "Run this search?",
      web: "Open this page?",
      agent: "Launch this subagent?",
      tasks: "Change the task list?",
      question: "Allow this question?",
      plan: "Follow this plan?",
      mcp: "Use this MCP tool?",
      other: "Use this tool?",
    } satisfies Record<Action, string>,
    from: (agent: string) => `Requested by subagent ${agent}`,
    effects: {
      allow_once: "Allow",
      allow_session: "Allow for this session",
      allow_always: "Always allow",
      accept_edits: "Allow all edits",
      deny: "Deny",
    },
    planEffects: {
      allow_once: "Follow this plan",
      allow_session: "Follow this plan",
      allow_always: "Follow this plan",
      accept_edits: "Follow without asking again",
      deny: "Keep discussing it",
    },
    planTitle: "Proposed plan",
    folderTitle: "Work in this folder?",
    folderBody: (tool: string) =>
      `${tool} will be able to read and edit files there. A folder can also contain settings that run code: only trust folders you know.`,
    folderEffects: {
      allow_once: "Trust this folder",
      allow_session: "Trust this folder",
      allow_always: "Trust all folders",
      accept_edits: "Trust this folder",
      deny: "Don’t open",
    },
    scope: (scope: string) => `Applies to ${scope}`,
    instead: "What to do instead? Optional",
    several: "You can choose more than one",
    other: "Other answer",
    otherHint: "Write another answer",
    secret: "Hidden answer",
    next: "Next",
    previous: "Previous",
    submit: "Send answer",
    skip: "Don’t answer",
    closed: "An answer was already given, here or in the terminal",
  },

  agents: {
    title: "Subagents",
    count: (count: number) => plural(count, "subagent", "subagents"),
    active: (count: number) => plural(count, "subagent working", "subagents working"),
    open: (name: string) => `View the conversation of ${name}`,
    back: "Back to the conversation",
    unnamed: "Subagent",
    self: "The subagent",
    others: (count: number) => (count === 1 ? "1 other" : `${count} others`),
    tokens: (count: string) => `${count} tokens`,
    empty: "This subagent hasn’t written anything yet",
  },

  status: {
    startingTitle: (tool: string) => `${tool} isn’t ready yet`,
    startingBody:
      "It may be waiting for an answer in the terminal: a folder to trust or an account sign-in.",
    readOnlyTitle: "Questions and permissions in the terminal",
    readOnlyBody:
      "This session was opened before chat was available. Your next sessions will answer them here.",
    tooOldTitle: (tool: string) => `This version of ${tool} doesn’t support chat`,
    tooOldBody: "Update the tool in Settings, or continue in the terminal.",
    closedTitle: (tool: string) => `${tool} is closed`,
    closedBody: "You can still read the conversation. Reopen the session to continue it.",
    interruptedTitle: "Session interrupted",
    interruptedBody: "Reopen it to continue the conversation.",
    agentTooOldTitle: "Chat needs the latest version of the agent",
    agentTooOldBody: "Update the agent in Settings, or continue in the terminal.",
    openTerminal: "Open the terminal",
  },
};
