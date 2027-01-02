import type { Measure, Schemas } from "../api";
import { here } from "./computer";
import { name } from "./plural";

type Phase = Schemas["SecurityPhase"];
interface MeasureText {
  label: string;
  off: string;
  on: (by?: string) => string;
  unknown: (by?: string) => string;
}

const active = (by?: string) => (by ? `مفعّل، عبر ${name(by)}` : "مفعّل");

const measures: Record<Measure, MeasureText> = {
  ssh: {
    label: "تسجيل الدخول بالمفتاح فقط",
    off: "كلمات المرور مقبولة، وهناك برامج آلية تجرّب تخمينها.",
    on: () => "يرفض SSH كلمات المرور.",
    unknown: () => "يتصل Merja عبر Tailscale، فلا يرى ما يقبله SSH من طرق أخرى.",
  },
  firewall: {
    label: "جدار الحماية",
    off: "لا يوجد على هذا الخادم. أما جدار الحماية لدى مزوّد الاستضافة فلا يمكن رؤيته من هنا.",
    on: active,
    unknown: (by) =>
      `${by ? name(by) : "جدار حماية"} قيد التشغيل، لكن يتعذّر على Merja معرفة ما يُسمح بمروره.`,
  },
  bans: {
    label: "الحظر التلقائي",
    off: "لا شيء يوقف عنوانًا يكرر محاولات تسجيل الدخول.",
    on: active,
    unknown: (by) => `${by ? name(by) : "أداة"} قيد التشغيل، لكن يبدو أن SSH غير خاضع للمراقبة.`,
  },
  updates: {
    label: "تحديثات الأمان",
    off: "تنتظر من يثبّتها.",
    on: (by) => (by ? `تُثبَّت تلقائيًا، عبر ${name(by)}` : "تُثبَّت تلقائيًا"),
    unknown: () => "الحالة غير معروفة.",
  },
};

const password =
  "اكتب كلمة مرور الخادم، ثم اضغط Enter. لن يظهر شيء أثناء الكتابة، ولا يحفظها Merja. إغلاق هذه النافذة يلغي الإعدادات.";
const phases: Record<Phase, string> = {
  applying: "حماية الخادم",
  confirm: "يتحقق Merja من قدرتك على الدخول",
  done: "طُبّقت الإعدادات",
  undone: "تراجع الخادم عن التغييرات",
  cancelled: "لم يتغير شيء",
  failed: "تعذّر تطبيق الإعدادات",
};

export const security = {
  section: "حماية الخادم",
  measures,
  ports: "المنافذ التي تبقى مفتوحة",
  portsBody: "يُغلق ما عداها أمام الإنترنت. ويبقى SSH الذي يستخدمه Merja مفتوحًا.",
  udp: (port: number) => `${port} UDP`,
  unnamed: "برنامج غير معروف",
  docker: "يتجاوز Docker جدار الحماية",
  dockerBody: "المنفذ الذي تنشره حاوية يبقى مكشوفًا للجميع. انشره على 127.0.0.1 ليبقى خاصًا.",
  key: "احتفظ بطريقة دخول ثانية",
  keyBody: `لن يمكن الدخول بعدها إلا بمفتاح، كالمفتاح الموجود على ${here}. تأكّد أولًا من أن وحدة تحكم الإنقاذ لدى مزوّد الاستضافة تُفتح.`,
  obstacles: {
    system: {
      title: "اضبط هذا بنفسك على هذا الخادم",
      body: "لا يستطيع Merja تطبيق هذه الإعدادات إلا على Debian وUbuntu.",
    },
    admin: {
      title: "تتطلب هذه الإعدادات مسؤول نظام",
      body: "لا يبدو أن حسابك يملك صلاحية المسؤول. أرسل السكريبت إلى من يدير هذا الخادم.",
    },
  } satisfies Record<Schemas["Obstacle"], { title: string; body: string }>,
  phases,
  help: {
    applying: password,
    confirm:
      "لا يلزمك فعل شيء: يعيد Merja الاتصال للتحقق من قدرتك على الدخول. أبقِ هذه النافذة مفتوحة. وإن لم يصل رد خلال ثلاث دقائق، يتراجع الخادم عن التغييرات.",
    done: "",
    undone: "لم ينجح أي اتصال جديد. عاد SSH وجدار الحماية كما كانا، وما زال بإمكانك الدخول.",
    cancelled: "بقيت إعداداتك كما هي.",
    failed: "التفاصيل في الطرفية. لم يُمس SSH ولا جدار الحماية.",
  } satisfies Record<Phase, string>,
  after: {
    applying: "أُغلقت الطرفية قبل الانتهاء. سيعود SSH وجدار الحماية كما كانا.",
    confirm: "أُغلقت الطرفية قبل الانتهاء. سيعود SSH وجدار الحماية كما كانا.",
    done: "",
    undone:
      "لم ينجح أي اتصال جديد. عاد SSH وجدار الحماية كما كانا، وما زال بإمكانك الدخول. أعد المحاولة بإعداد واحد في كل مرة لمعرفة الإعداد الذي يمنع الاتصال.",
    cancelled: "بقيت إعداداتك كما هي.",
    failed: "لم يُمس SSH ولا جدار الحماية. أعد المحاولة بعد بضع دقائق.",
  } satisfies Record<Phase, string>,
  notes: {
    firewall_kept: "كان على هذا الخادم جدار حماية مضبوط: تركه Merja كما هو.",
    bans_kept: "للحظر إعداداته الخاصة مسبقًا: تركها Merja كما هي.",
    ssh_kept: "يتبع SSH قواعد خاصة مسبقًا: تركها Merja كما هي.",
    ssh_refused: "رفض SSH الإعدادات الجديدة: ما زال يعمل بإعداداته.",
    firewall_refused: "لم يبدأ جدار الحماية على هذا الخادم: بقي متوقفًا.",
    bans_refused: "لم يبدأ fail2ban: أُزيل إعداده.",
  } as Record<string, string>,
  reboot: "يلزم إعادة تشغيل الخادم لإتمام تحديثاته.",
  script: "قراءة السكريبت قبل تشغيله",
  submit: "حماية الخادم",
};
