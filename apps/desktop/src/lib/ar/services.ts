import { name, plural } from "./plural";
import { here } from "./computer";
import { locale } from "../language";

const list = new Intl.ListFormat(locale(), { type: "conjunction" });

export const services = {
  title: "حالة الخدمات",
  loading: "جارٍ قراءة صفحات الحالة",
  offline: "سيعرف Merja الأدوات التي يتابعها حين يعود الخادم.",
  refresh: "تحديث الآن",
  readAt: (when: string) => `آخر قراءة ${when}`,

  verdict: {
    failing: (vendors: string[]) =>
      vendors.length === 1
        ? `عطل معلن لدى ${name(vendors[0] ?? "")}`
        : `أعطال معلنة لدى ${list.format(vendors.map(name))}`,
    failingBody:
      "إن كانت أداة لا تستجيب كما ينبغي الآن، فالأرجح أن هذا هو السبب. لا علاقة لخادمك بالأمر.",
    calm: "لا انقطاع معلن لدى مزوّديك",
    calmBody:
      "إن توقفت أداة عن الرد، فابدأ بالتحقق من جهتك: حساب سُجّل الخروج منه، أو حد بلغته، أو خادم غير متصل. وقد لا يكون انقطاع حديث جدًا قد أُعلن بعد.",
    watch: "لا انقطاع حاليًا في أدواتك",
    watchBody: "لكن أحد المزوّدين ما زال لديه أمر مفتوح، تجد وصفه أدناه.",
    partial: (names: string[]) => `تعذّرت قراءة حالة ${list.format(names.map(name))}`,
    partialBody: "لا يعلن المزوّدون الآخرون أي انقطاع. وسيعيد Merja المحاولة تلقائيًا.",
    unknown: "صفحات الحالة لا تستجيب",
    unknownBody: `تحقق من اتصال الإنترنت في ${here}، ثم أعد قراءة الحالة.`,
  },

  yours: "أدواتك",
  others: "أدوات أخرى",
  apart: "للاطلاع عبر الإنترنت",
  apartBody: "لا يستطيع Merja قراءة حالة هؤلاء المزوّدين.",
  noPage: "لا صفحة منشورة",
  page: "الصفحة الرسمية",
  openPage: (vendor: string) => `فتح صفحة حالة ${name(vendor)}`,

  levels: {
    operational: "تعمل كالمعتاد",
    maintenance: "قيد الصيانة",
    degraded: "أداء متدهور",
    partial_outage: "انقطاع جزئي",
    major_outage: "انقطاع عام",
    unknown: "حالة غير معروفة",
  },
  recovering: "عادت للعمل، وتحت المراقبة",
  phases: {
    investigating: "جارٍ البحث عن السبب.",
    identified: "عُرف السبب، والإصلاح جارٍ.",
    monitoring: "طُبّق الإصلاح، والمراقبة مستمرة.",
    maintenance: "الصيانة جارية.",
    other: "قيد المعالجة.",
  },
  since: (when: string) => `أُعلن العطل ${when}.`,
  uncertain: (vendor: string) => `لم تُحدَّد الخدمات المتأثرة لدى ${name(vendor)}.`,
  said: (vendor: string, when: string | undefined) =>
    `رسالة من ${name(vendor)}${when ? `، ${when}` : ""}`,
  noDetail: (vendor: string) => `لم يصدر عن ${name(vendor)} أي توضيح بعد.`,
  elsewhere: (count: number, vendor: string) =>
    `${plural(count, ["عطل آخر", "عطلان آخران", "أعطال أخرى", "عطلًا آخر", "عطل آخر"])} لدى ${name(vendor)}، دون صلة معلنة بهذه الأداة`,

  banner: (vendor: string, tool: string, state: string) =>
    `عطل معلن لدى ${name(vendor)} في ${name(tool)}: ${state.charAt(0).toLowerCase()}${state.slice(1)}`,
  bannerBody: "لا علاقة لخادمك بالأمر.",
  details: "عرض العطل",
};
