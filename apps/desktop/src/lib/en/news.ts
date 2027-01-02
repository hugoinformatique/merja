import type { Kind } from "@/features/news/notes";

export const news = {
  heading: "What’s new",
  open: "What’s new",
  preview: "See what changes",
  version: (version: string, date: string) => `${version}, ${date}`,
  kinds: {
    better: "Improved",
    fixed: "Fixed",
    security: "Security",
  } satisfies Record<Exclude<Kind, "new">, string>,
  phone: "On iPhone",
  earlier: (version: string) => `Version ${version}`,
  try: "Try it",
  tryLabel: (title: string) => `Try: ${title}`,
  all: "All versions",
  done: "Continue",
};
