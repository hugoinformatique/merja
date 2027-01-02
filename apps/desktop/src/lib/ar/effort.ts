import { name } from "./plural";

export const effort = {
  title: "تفكير الذكاء الاصطناعي",
  names: {
    off: "بلا تفكير",
    light: "منخفض",
    medium: "متوسط",
    strong: "عالٍ",
    stronger: "عالٍ جدًا",
    max: "أقصى",
  },
  phrases: {
    off: "يجيب مباشرة وبأقل تكلفة",
    light: "سريع واقتصادي",
    medium: "متوازن للعمل اليومي",
    strong: "يأخذ وقته في التحقق",
    stronger: "أبطأ، ويستهلك أكثر",
    max: "الأبطأ والأكثر استهلاكًا",
  },
  other: "المستوى المختار",
  reasons: {
    small_change: "تعديل صغير",
    draft: "مسودة",
    question: "سؤال قصير",
    feature: "ميزة واضحة المعالم",
    bug: "خلل برمجي يحتاج إلى فهم",
    edge_cases: "حالات حدّية للتحقق منها",
    refactor: "شيفرة لإعادة تنظيمها",
    tests: "اختبارات لكتابتها",
    design: "بنية برمجية لاختيارها",
    security: "مسألة أمنية",
    performance: "بطء يجب تعقب سببه",
    large: "أجزاء عدة في آن واحد",
  },
  said: (level: string, why: string) => `${name(level)}: ${why}.`,
  savedAdvice: (level: string, why: string) =>
    `هذا إعدادك. أما Merja فينصح بالمستوى “${name(level)}”: ${why}.`,
  take: (level: string) => `استخدام المستوى “${name(level)}”`,
  saved: (tool: string) => `إعدادك في ${name(tool)}.`,
  usual: "المستوى المعتاد لهذا النموذج.",
  model: "النموذج",
  toolModel: (model: string | undefined) =>
    model ? `نموذج الأداة (${name(model)})` : "نموذج الأداة",
  older: "النماذج الأقدم",
  prompt: "الطلب الأول، اختياري",
  promptHint: "صف ما تريد، مثلًا: صحّح الخطأ الإملائي في العنوان",
  pill: (level: string) => `التفكير: ${name(level)}`,
  lost: "التغيير الآن يفرض إعادة قراءة المحادثة كلها.",
  keep: (tool: string) => `سيُحفظ هذا المستوى في ${name(tool)} لجلساتك القادمة أيضًا.`,
  change: "تغيير",
  reading: "جارٍ قراءة المستويات",
  busy: "الجلسة لا تزال تعمل. يمكنك التغيير حين تنتهي.",
  reopen: "يستأنف Vibe المحادثة بإعدادك المحفوظ.",
};

export const effortFailures = {
  effort_unavailable: {
    what: "هذا الإعداد غير متاح هنا",
    fix: "أداة هذه الجلسة لا تسمح بتغييره من Merja.",
  },
  invalid_effort: {
    what: "هذا المستوى غير متوفر لهذا النموذج",
    fix: "أغلق القائمة ثم افتحها من جديد، واختر أحد المستويات المعروضة.",
  },
  effort_unchanged_screen: {
    what: "لم يتغير المستوى",
    fix: "لم تكن شاشة الأداة كما هو متوقع، فلم يغيّر Merja شيئًا. افتح الطرفية لترى ما تعرضه، ثم أعد المحاولة.",
  },
  effort_needs_default: {
    what: "سيصبح هذا المستوى إعدادك الدائم",
    fix: "أكّد التغيير ليُحفظ لجلساتك القادمة أيضًا.",
  },
  prompt_unavailable: {
    what: "الطرفية لا تقبل طلبًا",
    fix: "امسح الطلب الأول، أو اختر وكيلًا.",
  },
};
