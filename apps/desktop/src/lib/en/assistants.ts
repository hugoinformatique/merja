import { plural } from "./plural";
import { away, here } from "./computer";

const access: Record<string, string | undefined> = {
  antigravity: "with your account",
  gemini: "Gemini API key or enterprise license",
  vibe: "account or API key",
  kimi: "Kimi subscription or API key",
  qwen: "Qwen subscription or API key",
  grok: "replaces Cursor, account or API key",
  copilot: "Copilot subscription",
  kiro: "Kiro account",
  junie: "subscription or API key",
  devin: "Devin account",
  amp: "with your account",
  droid: "with your account",
  auggie: "with a subscription",
  opencode: "free model to get started",
  goose: "provider of your choice",
  cline: "account or API key",
  kilo: "free models to get started",
  crush: "API key of your choice",
  pi: "provider of your choice",
};

export const assistants = {
  more: (count: number) => `Choose from ${plural(count, "other tool", "other tools")}`,
  about: `Each one opens in its own terminal and keeps going when ${here} is ${away}. Chat and usage remain specific to Claude Code and Codex.`,
  ownModel: "With their vendor’s account",
  anyModel: "With the model of your choice",
  install: "Install",
  next: "Installed. Open it from “New session” and it will guide you through signing in.",
  updateNamed: (name: string) => `Update ${name}`,
  access,
};
