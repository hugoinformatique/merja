import { locale } from "../language";
import { name as isolate, plural } from "./plural";

const list = new Intl.ListFormat(locale(), { type: "conjunction" });

export const issues = {
  tab: "المشكلات",
  tabs: "ما تعرضه هذه الصفحة",
  loading: "جارٍ القراءة من GitHub",
  offline: "سيقرأ Merja من GitHub من جديد فور عودة الخادم.",
  all: "كل المشكلات",
  verdict: {
    mine: (count: number) =>
      plural(count, [
        "مشكلة واحدة مسندة إليك",
        "مشكلتان مسندتان إليك",
        "مشكلات مسندة إليك",
        "مشكلة مسندة إليك",
        "مشكلة مسندة إليك",
      ]),
    open: (count: number) =>
      plural(count, [
        "مشكلة مفتوحة واحدة",
        "مشكلتان مفتوحتان",
        "مشكلات مفتوحة",
        "مشكلة مفتوحة",
        "مشكلة مفتوحة",
      ]),
    none: "لا مشكلات مفتوحة",
    body: "تصف المشكلة خللًا أو طلبًا. يمكنك إسنادها إلى وكيل.",
  },
  groups: { mine: "المسندة إليك", others: "الأخرى" },
  noneTitle: "لا مشروع مرتبطًا بـ GitHub",
  noneBody: "تظهر هنا المشكلات للمشاريع التي يوجد مستودعها البعيد على github.com.",
  by: (number: number, author: string, when: string | undefined, where: string | undefined) =>
    [`${isolate(`#${number}`)} من ${isolate(author)}`, when, where].filter(Boolean).join("، "),
  taken: "تتولاها جلسة",
  proposed: (number: number) => `طلب السحب ${isolate(`#${number}`)} مفتوح`,
  more: (shown: number, open: number, name: string) =>
    `في ${isolate(name)} ${plural(open, [
      "مشكلة مفتوحة واحدة",
      "مشكلتان مفتوحتان",
      "مشكلات مفتوحة",
      "مشكلة مفتوحة",
      "مشكلة مفتوحة",
    ])}. يعرض Merja أحدثها تعديلًا، وعددها ${shown}.`,
  hidden: (names: string[]) =>
    `لا يُظهر GitHub مشكلات ${list.format(names.map((item) => isolate(item)))}. قد تكون معطّلة في المستودع، أو لا يملك هذا الحساب الوصول إليها.`,

  opened: (number: number, project: string, when: string | undefined) =>
    [`المشكلة ${isolate(`#${number}`)}`, isolate(project), when && `فُتحت ${when}`]
      .filter(Boolean)
      .join("، "),
  author: (name: string) => `كتبها ${isolate(name)}`,
  labels: (names: string[]) => `التسميات: ${list.format(names.map((item) => isolate(item)))}`,
  assignees: (names: string[]) => `مسندة إلى ${list.format(names.map((item) => isolate(item)))}`,
  pull: (number: number) => `عرض طلب السحب ${isolate(`#${number}`)}`,
  closed: "هذه المشكلة مغلقة.",
  github: "العرض على GitHub",
  description: "الوصف",
  noDescription: "لا وصف",
  discussion: "النقاش",
  cut: "التعليقات الأقدم غير معروضة. تجدها على GitHub.",
  gone: "حساب محذوف",

  openSession: "فتح الجلسة",
  give: "إسناد إلى وكيل",
  dialog: {
    title: "إسناد هذه المشكلة إلى وكيل",
    what: "يفتح Merja جلسة في نسخة من المشروع على فرعها الخاص. يصلح الوكيل الخلل ويتحقق منه ثم يفتح طلب سحب، مع تعليمات بعدم دمجه.",
    strangers: "يمكن لأي شخص كتابة مشكلة. أعد قراءتها قبل إسنادها.",
    tool: "الأداة",
    account: "الحساب",
    advised: (name: string) => `${isolate(name)}، موصى به`,
    note: "تعليماتك، اختيارية",
    hint: "مثلًا: ابدأ بكتابة اختبار يُظهر المشكلة",
    none: "ثبّت Claude Code أو Codex وسجّل الدخول لإسناد مشكلة.",
    confirm: "إسناد المشكلة",
  },
};

export const issueFailures = {
  issue_not_found: {
    what: "لا يُظهر GitHub هذه المشكلة",
    fix: "ربما حُذفت أو نُقلت. عُد إلى القائمة.",
  },
  issue_in_progress: {
    what: "تتولى جلسة هذه المشكلة بالفعل",
    fix: "افتحها، أو أنهها قبل بدء جلسة أخرى.",
  },
};
