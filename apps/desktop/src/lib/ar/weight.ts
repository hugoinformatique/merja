import { name as isolated, plural } from "./plural";

export const weight = {
  title: "عند بدء الجلسة",
  tool: "الأداة والحساب",
  about:
    "تُعاد قراءة التعليمات والمهارات وخوادم MCP مع كل رسالة. قِس حجمها في هذا المشروع دون أن تستهلك شيئًا.",
  measure: "قياس",
  again: "إعادة القياس",
  measuring: "جارٍ القياس",
  needsSession: (tool: string) =>
    `لا يُعرف حجم البداية في ${isolated(tool)} إلا بعد جلسة في هذا المشروع.`,
  changed: "عُطّل عنصر أو أُعيد تفعيله منذ القياس.",
  measured: (tokens: string) => `${tokens} من الرموز قبل أي عمل`,
  estimated: (tokens: string) => `نحو ${tokens} من الرموز قبل أي عمل`,
  first: (tokens: string, when: string) => `آخر جلسة: ${tokens} من الرموز عند أول رد، ${when}`,
  date: (when: string) => `قيس ${when}`,
  kinds: {
    system: "تعليمات الأداة",
    tools: "الأدوات المدمجة",
    instructions: "تعليماتك",
    skills: "المهارات",
    mcp: "خوادم MCP",
    other: "غير مفصّل",
  },
  about_amount: (tokens: string) => `نحو ${tokens}`,
  unknown: "غير معروف",
  sources: { measured: "مقيس", estimated: "تقديري" },
  count: (count: number) => plural(count, ["عنصر واحد", "عنصران", "عناصر", "عنصرًا", "عنصر"]),
  cutCount: (count: number) =>
    plural(count, ["واحد معطّل", "اثنان معطّلان", "معطّلة", "معطّلًا", "معطّل"]),
  neverUsed: (name: string, sessions: number, tokens: string) =>
    `لم يُستخدم “${isolated(name)}” في أي من آخر ${plural(sessions, ["جلسة واحدة", "جلستين", "جلسات", "جلسة", "جلسة"])}: ${tokens} من الرموز عند كل بداية.`,
  cut: "تعطيل هنا",
  used: (used: number, sessions: number) =>
    used === 0
      ? `لم يُستخدم قط خلال ${plural(sessions, ["جلسة واحدة", "جلستين", "جلسات", "جلسة", "جلسة"])}`
      : `استُخدم في ${used} من أصل ${plural(sessions, ["جلسة واحدة", "جلستين", "جلسات", "جلسة", "جلسة"])}`,
  duplicate: "موجود في مجلدين",
  off: "معطّل في هذا المشروع",
  load: (name: string) => `تحميل ${isolated(name)} في هذا المشروع`,
  more: (count: number) =>
    `عرض ${plural(count, ["عنصر آخر", "عنصرين آخرين", "عناصر أخرى", "عنصرًا آخر", "عنصر آخر"])}`,
  scope: "يسري التعطيل على الجلسات القادمة لهذا المشروع التي تُفتح عبر Merja. لا تتغير إعداداتك.",
};

export const weightFailures = {
  cannot_cut: {
    what: "لا يمكن تعطيل هذا العنصر",
    fix: "تحمّله أداة هذا المشروع دائمًا.",
  },
};
