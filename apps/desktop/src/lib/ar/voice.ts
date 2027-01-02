import type { Schemas } from "@/lib/api";
import { on } from "../platform";
import { name as isolate } from "./plural";

type Service = Schemas["VoiceService"];

export const voice = {
  title: "الإملاء",
  dictate: "إملاء",
  cancel: "إلغاء الإملاء",
  finish: "إنهاء الإملاء",
  asking: "جارٍ فتح الميكروفون",
  recording: "جارٍ التسجيل",
  silent: "الميكروفون لا يلتقط شيئًا",
  writing: "جارٍ تحويل الصوت إلى نص",
  retry: "إعادة المحاولة",
  dismiss: "إغلاق",

  services: {
    openai: "OpenAI",
    groq: "Groq",
    wispr: "Wispr Flow",
    own: "خادمي",
  } satisfies Record<Service, string>,
  service: "خدمة التحويل إلى نص",
  none: "لم تُختر أي خدمة. سيطلبها منك زر الميكروفون في المحادثة.",
  choose: "اختيار خدمة",
  change: "تغيير",
  summary: (service: string, language: string | undefined) =>
    language
      ? `${isolate(service)}، ${isolate(language)}`
      : `${isolate(service)}، تُعرف اللغة تلقائيًا`,

  remote:
    "ينتقل صوتك من خادمك إلى هذه الخدمة، فتحوّله إلى نص وتحتسب التكلفة على حسابك. لا يحتفظ Merja بالتسجيل.",
  local:
    "لا يذهب صوتك إلا إلى هذا العنوان. يناسب whisper.cpp وfaster-whisper وLocalAI وكل خدمة متوافقة مع واجهة OpenAI البرمجية.",
  key: "مفتاح API",
  keyKept: "محفوظ مسبقًا",
  keyHint: "يبقى على خادمك، ولا يمكن قراءته من جديد.",
  keyHintWispr: "تمنح Wispr Flow مفاتيح API عند الطلب. الاشتراك في تطبيقها لا يتضمن مفتاحًا.",
  keyOptional: "المفتاح (اختياري)",
  getKey: (service: string) => `إنشاء مفتاح لدى ${isolate(service)}`,
  url: "العنوان",
  urlHint: `كما يُرى من خادمك. إن كان هو من يحوّل الصوت: \u2068http://127.0.0.1:8080\u2069. وإن كان ${on("جهاز Mac لديك", "الكمبيوتر لديك")}: عنوانه على Tailscale.`,
  model: "النموذج (اختياري)",
  modelHint: "املأه إن كان خادمك يوفر أكثر من نموذج.",
  language: "اللغة المنطوقة",
  anyLanguage: "تُعرف تلقائيًا",
  save: "تجربة وحفظ",
  saving: "جارٍ التجربة",
  forget: "نسيان هذه الخدمة",
};
