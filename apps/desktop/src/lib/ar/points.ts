import { locale } from "../language";
import { name as isolate, plural } from "./plural";

const list = new Intl.ListFormat(locale(), { type: "conjunction" });
/** Au-delà, le brouillon nomme le nombre plutôt que chaque fichier. */
const NAMED = 8;

export const points = {
  title: "الرجوع إلى نقطة سابقة",
  intro: "يحفظ Merja حالة ملفاتك قبل كل طلب. الرجوع يغيّر ملفاتك، لا المحادثة.",
  loading: "جارٍ قراءة الحالات المحفوظة",
  offline: "سيقرأ Merja الحالات المحفوظة من جديد فور عودة الخادم.",
  empty: "لا حالة محفوظة بعد. يحفظ Merja حالة مع كل طلب ترسله.",
  before: "الرجوع إلى ما قبل هذا الطلب",
  beforeRestore: "قبل الرجوع إلى حالة سابقة",
  unnamed: "نص الطلب غير متوفر",
  access: {
    no_repository: {
      title: "لا مستودع Git في هذا المجلد",
      body: "يتطلب الرجوع مستودع Git فيه إيداع واحد على الأقل.",
    },
    too_large: {
      title: "هذا المستودع كبير جدًا",
      body: "فيه ملفات غير متتبَّعة أكثر من أن تُحفظ حالتها مع كل طلب. أضف إلى ملف “\u2068.gitignore\u2069” ما لا حاجة إلى تتبعه.",
    },
    unsupported: {
      title: "لا تحفظ هذه الجلسة الحالات",
      body: "تحفظها جلسات Claude Code وCodex فقط.",
    },
  },

  detailTitle: "الرجوع إلى ما قبل هذا الطلب",
  undoTitle: "إلغاء رجوع",
  reading: "جارٍ مقارنة الملفات",
  changes: (count: number) =>
    plural(count, ["سيتغير ملف واحد", "سيتغير ملفان", "ملفات ستتغير", "ملفًا سيتغير", "ملف سيتغير"]),
  signs: "الأسطر المعلّمة بـ + تعود إلى ملفاتك، والمعلّمة بـ − تخرج منها.",
  same: "ملفاتك في هذه الحالة أصلًا.",
  noPreview: "المعاينة غير متوفرة",
  cut: (shown: number, total: number) => `الملفات المعروضة: ${shown} من ${total}.`,
  kept: "هذه الملفات أكبر من أن تُحفظ، فتبقى كما هي",
  commits: (count: number) =>
    count === 1
      ? "يبقى في السجلّ إيداع واحد أُجري منذ ذلك."
      : count === 2
        ? "يبقى في السجلّ إيداعان أُجريا منذ ذلك."
        : `تبقى في السجلّ الإيداعات المُجراة منذ ذلك، وعددها ${count}.`,
  commitsUnknown: "عدد الإيداعات المُجراة منذ ذلك: غير متوفر.",
  shared: (names: string[]) =>
    `يشارك في هذا المجلد أيضًا: ${list.format(names.map((item) => isolate(item)))}. ستُلغى كذلك تغييرات ${names.length === 1 ? "هذه الجلسة" : "هذه الجلسات"} منذ هذا الطلب.`,
  otherSession: "جلسة أخرى",
  quoted: (words: string) => `“${isolate(words)}”`,
  conversation: "أما المحادثة فلا تعود إلى الوراء: يتذكر الوكيل ما فعله.",
  back: "عرض كل الحالات",
  confirm: "استعادة هذه الحالة",

  done: (count: number) =>
    plural(count, [
      "عاد ملف واحد إلى حالته السابقة.",
      "عاد ملفان إلى حالتهما السابقة.",
      "ملفات عادت إلى حالتها السابقة.",
      "ملفًا عاد إلى حالته السابقة.",
      "ملف عاد إلى حالته السابقة.",
    ]),
  drafted: "تنتظر رسالة لتنبيه الوكيل في حقل إدخال المحادثة. لا تُرسل إلا إذا أرسلتها.",
  undo: "إلغاء هذا الرجوع",
  undone: (count: number) =>
    `أُلغي الرجوع. ${plural(count, [
      "عاد ملف واحد إلى حالته.",
      "عاد ملفان إلى حالتهما.",
      "ملفات عادت إلى حالتها.",
      "ملفًا عاد إلى حالته.",
      "ملف عاد إلى حالته.",
    ])}`,
  draft: (files: string[], total: number) =>
    total <= NAMED && files.length === total
      ? `عادت الملفات إلى حالتها السابقة: ${files.map((item) => isolate(item)).join("، ")}. أعد قراءتها قبل المتابعة.`
      : `عادت الملفات إلى حالتها السابقة، وعدد الملفات المتغيرة ${total}. أعد قراءة ما تعتمد عليه منها قبل المتابعة.`,

  busy: {
    title: "هناك جلسة تعمل في هذا المجلد",
    body: "انتظر حتى تنتهي، أو أجب عن سؤالها، ثم أعد المحاولة.",
  },
  noRepositoryTitle: "لم يعد في هذا المجلد مستودع Git",
};

export const pointFailures = {
  restore_blocked: {
    what: "الرجوع متعذّر",
    fix: "هناك ملف لا يحفظه Merja يشغل مكان ملف يجب استعادته. انقله ثم أعد المحاولة.",
  },
  restore_failed: {
    what: "تعذّر الرجوع",
    fix: "توضح التفاصيل التقنية حالة ملفاتك. تحقق منها قبل المتابعة.",
  },
  point_not_found: {
    what: "لم تعد هذه الحالة محفوظة",
    fix: "عُد إلى القائمة واختر حالة أخرى.",
  },
  points_unsupported: {
    what: "لا تحفظ هذه الجلسة الحالات",
    fix: "تحفظها جلسات Claude Code وCodex فقط.",
  },
  points_too_large: {
    what: "هذا المستودع كبير جدًا",
    fix: "أضف إلى ملف “\u2068.gitignore\u2069” ما لا حاجة إلى تتبعه، ثم أعد المحاولة.",
  },
};
