import { name as isolated, plural } from "./plural";
import { away, here } from "./computer";

const access: Record<string, string | undefined> = {
  antigravity: "بحسابك",
  gemini: "مفتاح Gemini API أو رخصة مؤسسات",
  vibe: "حساب أو مفتاح API",
  kimi: "اشتراك Kimi أو مفتاح API",
  qwen: "اشتراك Qwen أو مفتاح API",
  grok: "يحل محل Cursor، حساب أو مفتاح API",
  copilot: "اشتراك Copilot",
  kiro: "حساب Kiro",
  junie: "اشتراك أو مفتاح API",
  devin: "حساب Devin",
  amp: "بحسابك",
  droid: "بحسابك",
  auggie: "باشتراك",
  opencode: "نموذج مجاني للبدء",
  goose: "مزوّد من اختيارك",
  cline: "حساب أو مفتاح API",
  kilo: "نماذج مجانية للبدء",
  crush: "مفتاح API من اختيارك",
  pi: "مزوّد من اختيارك",
};

export const assistants = {
  more: (count: number) =>
    `الاختيار من ${plural(count, ["أداة أخرى", "أداتين أخريين", "أدوات أخرى", "أداة أخرى", "أداة أخرى"])}`,
  about: `تُفتح كل أداة في طرفيتها وتواصل العمل بينما ${here} ${away}. أما المحادثة ومتابعة الاستخدام فتبقيان خاصتين بأداتي Claude Code وCodex.`,
  ownModel: "بحساب من الشركة المطوّرة",
  anyModel: "بالنموذج الذي تختاره",
  install: "تثبيت",
  next: "ثُبّتت الأداة. افتحها من “جلسة جديدة”، وسترشدك إلى تسجيل الدخول.",
  updateNamed: (name: string) => `تحديث ${isolated(name)}`,
  access,
};
