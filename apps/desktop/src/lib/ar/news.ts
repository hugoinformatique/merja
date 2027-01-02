import type { Kind } from "@/features/news/notes";
import { name } from "./plural";

export const news = {
  heading: "ما الجديد",
  open: "ما الجديد",
  preview: "الاطلاع على التغييرات",
  version: (version: string, date: string) => `${name(version)}، ${date}`,
  kinds: {
    better: "تحسين",
    fixed: "إصلاح",
    security: "أمان",
  } satisfies Record<Exclude<Kind, "new">, string>,
  phone: "على iPhone",
  earlier: (version: string) => `الإصدار ${name(version)}`,
  try: "تجربة",
  tryLabel: (title: string) => `تجربة: ${name(title)}`,
  all: "كل الإصدارات",
  done: "متابعة",
};
