import { plural } from "./plural";

export const today = {
  previous: "اليوم السابق",
  next: "اليوم التالي",
  loading: "جارٍ قراءة أحداث اليوم",
  offline: "سيظهر الملخص حالما يستجيب الخادم من جديد.",
  outdated: "حدّث الوكيل لقراءة ملخص اليوم",
  empty: "لا شيء في هذا اليوم",
  emptyBody: "لا محادثات ولا إيداعات ولا مهام مجدولة.",
  states: {
    working: "يعمل",
    waiting: "بانتظار ردّك",
    limited: "بلغ الحد",
    done: "انتهى",
    resumes: "سيُستأنف تلقائيًا",
  },
  asked: "الطلب",
  answered: "الرد",
  unnamed: "محادثة بلا اسم",
  commits: "الإيداعات",
  moreCommits: (count: number) =>
    plural(count, ["إيداع آخر", "إيداعان آخران", "إيداعات أخرى", "إيداعًا آخر", "إيداع آخر"]),
  elsewhere: "خارج المشاريع",
  routines: "المهام المجدولة",
  usage: "الاستخدام",
  unknownAccount: "حساب مُزال",
  failures: {
    conversation_not_found: {
      what: "تعذّر العثور على هذه المحادثة",
      fix: "مُسح سجلّها من الخادم.",
    },
    folder_missing: {
      what: "لم يعد مجلد هذه المحادثة موجودًا",
      fix: "لا تستطيع الأداة استئنافها من دونه.",
    },
  },
};
