import { name as isolate, plural } from "./plural";
import { on } from "../platform";

export const panel = {
  title: "Merja",
  label: on("Merja، شريط القوائم", "Merja، منطقة الإعلام"),
  open: "فتح Merja",
  openIn: "الفتح في Merja",
  add: "طلب جديد",
  back: "رجوع",
  loading: "جارٍ التحميل",
  groups: {
    asking: "بانتظار ردّك",
    working: "يعمل",
    done: "انتهى",
    recent: "الجلسات الأخيرة",
  },
  state: {
    asking: "بانتظار ردّك",
    working: "يعمل",
    done: "انتهى",
    idle: "خامل",
    interrupted: "متوقفة",
  },
  terminal: "طرفية، تُفتح في Merja",
  noServerTitle: "لا خادم",
  noServerBody: "أضف خادمًا في Merja لمتابعة وكلائك من هنا.",
  emptyTitle: "لا جلسات",
  emptyBody: "ستظهر جلساتك هنا.",
  offline: "غير متصل",
  offlineServer: (name: string) => `${isolate(name)} غير متصل`,
  offlineBody: "ستعود جلساته مع عودة الاتصال.",
  waiting: (count: number) =>
    plural(count, ["رد واحد مطلوب", "ردّان مطلوبان", "ردود مطلوبة", "ردًّا مطلوبًا", "رد مطلوب"]),
  new: {
    title: "طلب جديد",
    project: "المشروع",
    noProject: "المجلد الشخصي",
    tool: "الأداة",
    noTool: "لا توجد على هذا الخادم أداة تدعم المحادثة.",
    text: "طلبك",
    placeholder: "صف ما تريد فعله",
    send: "إرسال",
    unsent: "لم يُرسل طلبك. تجده في حقل الإدخال.",
  },
};
