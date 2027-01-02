import { name as isolated, plural } from "./plural";

export const usage = {
  title: "الاستخدام",
  loading: "جارٍ تحميل الاستخدام",
  offlineStale: "هذه الأرقام من آخر اتصال بالخادم.",
  offlineEmpty: "سيظهر الاستخدام حين يعود الخادم إلى الاستجابة.",
  indexing: "جارٍ قراءة السجل",
  indexingBody: "الأرقام جزئية، وستكتمل تلقائيًا.",
  noAccounts: "لا حسابات لمتابعتها",
  noAccountsBody: "ثبّت Claude Code أو Codex على الخادم لترى استخدامهما.",

  quota: {
    short: { 300: "5 س", 10080: "7 ي" },
    spans: { 300: "5 ساعات", 10080: "7 أيام" },
    used: (share: string, span: string, when: string | undefined) =>
      `استُخدم ${share} من حد ${span}${when ? `، يتجدد ${when}` : ""}`,
    renewed: (span: string) => `تجددت فترة ${span}`,
    unknown: (span: string) => `فترة ${span}، الحدود غير معروفة بعد`,
    reached: (when: string | undefined) => (when ? `بلغت الحد، يتجدد ${when}` : "بلغت الحد"),
    reachedShort: (when: string | undefined) => (when ? `الحد، يتجدد ${when}` : "بلغت الحد"),
    change: (account: string) => `الحساب ${isolated(account)}، تبديل الحساب`,
    seeUsage: "عرض الاستخدام",
    main: "الرئيسي",
    advised: "موصى به",
    rest: (share: string) => `بقي ${share}`,
    restUnknown: "غير معروف",
    renews: (when: string) => `يتجدد ${when}`,
    renewedShort: "تجدد",
    expiring: (span: string, minutes: number, rest: string) => {
      const hours = Math.floor(minutes / 60);
      const left =
        minutes < 60
          ? `${minutes} د`
          : hours < 24
            ? `${hours} س ${String(minutes % 60).padStart(2, "0")} د`
            : `${Math.floor(hours / 24)} ي ${hours % 24} س`;
      return `موصى به: من حد ${span} سيضيع ${rest} بعد ${left}`;
    },
    room: (rest: string) => `موصى به: صاحب أكبر هامش، بقي ${rest}`,
    least: (rest: string) => `موصى به لعدم وجود أفضل منه: بقي ${rest}`,
    noLimits: "موصى به: لم يبق لدى الحسابات الأخرى هامش يذكر",
    others: "موصى به: الحسابات الأخرى بلغت حدها",
    blocked: (when: string | undefined) =>
      when ? `كل حساباتك بلغت حدها، ويتجدد هذا الحساب ${when}` : "كل حساباتك بلغت حدها",
  },

  limits: "حدود اشتراكاتك",
  plan: (plan: string) => `اشتراك ${isolated(plan)}`,
  window: (minutes: number) => {
    if (minutes % 1440 === 0)
      return `فترة ${plural(minutes / 1440, ["يوم واحد", "يومين", "أيام", "يومًا", "يوم"])}`;
    if (minutes % 60 === 0)
      return `فترة ${plural(minutes / 60, ["ساعة واحدة", "ساعتين", "ساعات", "ساعة", "ساعة"])}`;
    return `فترة ${plural(minutes, ["دقيقة واحدة", "دقيقتين", "دقائق", "دقيقة", "دقيقة"])}`;
  },
  used: "مستخدم",
  meter: (account: string, window: string) => `${isolated(account)}، ${window.toLowerCase()}`,
  near: "قريب من الحد",
  critical: "أوشكت على بلوغ الحد",
  reached: "بلغت الحد",
  resets: (when: string) => `يتجدد ${when}`,
  resetUnknown: "موعد التجدد غير معروف",
  renewed: "تجدد",
  renewedBody: "تجددت الفترة منذ آخر قراءة.",
  missingWindow: "لا قراءة حالية لهذه الفترة.",
  limitsMissing: "الحدود غير متاحة",
  limitsWhy: {
    claude: "تظهر بعد أول رد من Claude Code مشغَّل من Merja.",
    codex: "تظهر بعد جلسة Codex.",
  },
  observed: (since: string) => `آخر قراءة ${since}`,

  savings: {
    title: "تقليل الاستهلاك",
    cached:
      "مما يعيد وكلاؤك قراءته يأتي من الذاكرة المؤقتة بسعر مخفض. مع كل رد يعيد الوكيل قراءة المحادثة كلها، وتُحسب بالرموز، وهي أجزاء من الكلمات.",
    restore: "استعادة",
    restored: (name: string) => `أُزيل ${isolated(name)}. ستستفيد جلساتك القادمة من ذلك.`,
    calm: "لا شيء يحتاج إلى إصلاح: إعداداتك تدع الذاكرة المؤقتة تؤدي عملها.",
    where: (name: string, path: string) =>
      `سيُزال الإعداد ${isolated(name)} الموجود في ${isolated(path)}.`,
    byHand: (name: string, path: string, line: number | undefined) =>
      `أزل ${isolated(name)} يدويًا من ${isolated(path)}${line ? `، السطر ${line}` : ""}.`,
    settings: {
      cache_off: {
        title: "الذاكرة المؤقتة معطلة",
        body: "يعيد وكلاؤك قراءة كل شيء بالسعر الكامل.",
      },
      cache_short: {
        title: "تُمسح الذاكرة المؤقتة بعد 5 دقائق",
        body: "يختار Claude Code افتراضيًا المدة المناسبة لحسابك.",
      },
      tools_upfront: {
        title: "توصف كل أدوات MCP في كل رسالة",
        body: "لا يحمّلها Claude Code افتراضيًا إلا عند الحاجة.",
      },
      compaction_off: {
        title: "لم تعد المحادثات الطويلة تُلخَّص",
        body: "يلخّصها Claude Code افتراضيًا قبل أن تتجاوز السعة.",
      },
      long_instructions: { title: "", body: "" },
    },
    habits: {
      long: {
        title: "محادثاتك طويلة",
        body: (average: string) =>
          `يعيد كل رد قراءة ${average} من الرموز في المتوسط. لموضوع جديد، افتح محادثة جديدة. ولمتابعة الموضوع نفسه، اكتب ${isolated("/compact")}: سيحتفظ الوكيل بملخص.`,
      },
      pauses: {
        title: "التوقف الطويل يفرض إعادة قراءة كل شيء",
        body: (times: number, tokens: string) =>
          `بعد ${plural(times, ["توقف واحد", "توقفين", "توقفات", "توقفًا", "توقف"])}، أُعيدت قراءة ${tokens} من الرموز دون ذاكرة مؤقتة. تُمسح هذه الذاكرة بعد نحو ساعة بلا رسائل مع الاشتراك، وبعد 5 دقائق مع مفتاح API. اكتب ${isolated("/compact")} قبل أن تبتعد.`,
      },
      switches: {
        title: "تغيير النموذج أثناء المحادثة يفرض إعادة قراءة كل شيء",
        body: (times: number, tokens: string) =>
          `بعد ${plural(times, ["تغيير واحد للنموذج", "تغييرين للنموذج", "تغييرات للنموذج", "تغييرًا للنموذج", "تغيير للنموذج"])}، أُعيدت قراءة ${tokens} من الرموز دون ذاكرة مؤقتة. اختر النموذج في بداية المحادثة.`,
      },
    },
    instructions: {
      user: "تعليماتك العامة طويلة",
      project: (name: string) => `تعليمات ${isolated(name)} طويلة`,
      body: (lines: number) =>
        `تتكون من ${plural(lines, ["سطر واحد", "سطرين", "أسطر", "سطرًا", "سطر"])}، وتُعاد قراءتها في كل محادثة. ينصح Claude Code بإبقائها دون 200 سطر.`,
      ask: "طلب ذلك من Claude",
      draft: (path: string) =>
        `يتجاوز الملف ${isolated(path)} 200 سطر، وأنت تعيد قراءته في كل محادثة. اقترح عليّ نسخة أقصر تحتفظ بكل القواعد المفيدة، وأرني ما ستحذفه قبل تعديل الملف.`,
    },
  },

  daily: "الرموز يوميًا",
  period: "الفترة",
  days: (count: number) => plural(count, ["يوم واحد", "يومان", "أيام", "يومًا", "يوم"]),
  total: (total: string, days: number) =>
    `${total} من الرموز خلال ${plural(days, ["يوم واحد", "يومين", "أيام", "يومًا", "يوم"])}`,
  empty: (days: number) =>
    `لم تُسجَّل أي رموز خلال ${plural(days, ["يوم واحد", "يومين", "أيام", "يومًا", "يوم"])}`,
  emptyBody: "تظهر الرموز بعد أول رد من Claude Code أو Codex.",
  chart: "الرموز يوميًا، استخدم السهمين الأيمن والأيسر للتنقل بين الأيام",
  dayNone: "لا بيانات",
  dayTotal: (total: string) => `${total} من الرموز`,
  breakdown: "التوزيع حسب الحساب",
  account: "الحساب",
  allAccounts: "كل الحسابات",
  input: "الإدخال",
  output: "الإخراج",
  cacheRead: "قراءة الذاكرة المؤقتة",
  cacheWrite: "كتابة الذاكرة المؤقتة",
  sum: "المجموع",
  noData: "غير متاح",

  projects: "حسب المشروع",
  outside: "خارج المشاريع",
  lessThanOne: "أقل من 1%",

  sessions: "الجلسات الجارية",
  noSessions: "لا جلسات وكلاء جارية",
  unnamed: "جلسة بلا اسم",
  context: "السياق المستخدم",
  contextMeter: (name: string) => `السياق المستخدم في ${isolated(name)}`,
  contextHigh: "السياق شبه ممتلئ",
  model: "النموذج",
  tokens: "الرموز",
  cost: "القيمة بأسعار API",
  costIncluded: "مشمولة إن كان لديك اشتراك",
};
