import { name as isolate } from "./plural";

export const prompts = {
  title: "الطلبات المحفوظة",
  search: "تصفية الطلبات",
  empty: "لا طلبات محفوظة",
  emptyBody: "احفظ العبارات التي تتكرر: ستجدها على كل أجهزتك.",
  none: "لا طلب مطابقًا",
  loading: "جارٍ تحميل الطلبات",
  save: "حفظ هذا الطلب",
  add: "إضافة طلب",
  program: (name: string) => `جدولة ${isolate(name)}`,
  edit: (name: string) => `تعديل ${isolate(name)}`,
  remove: (name: string) => `حذف ${isolate(name)}`,
  everywhere: "في كل مكان",
  elsewhere: "المشروع غير موجود",
  here: (project: string) => `في ${isolate(project)}`,
  newTitle: "حفظ طلب",
  editTitle: "تعديل الطلب",
  name: "الاسم",
  nameMissing: "أدخل اسمًا لهذا الطلب",
  text: "الطلب",
  textMissing: "اكتب الطلب",
  scope: "مكان اقتراحه",
  submit: "حفظ",
  removeTitle: (name: string) => `حذف “${isolate(name)}”؟`,
  removeBody: "سيختفي من كل أجهزتك. تبقى الرسائل المرسلة سابقًا.",
  removeConfirm: "حذف",
  failures: {
    prompt_not_found: {
      what: "لم يعد هذا الطلب موجودًا",
      fix: "حُذف، ربما من جهاز آخر.",
    },
    too_many_prompts: {
      what: "مئتا طلب على الأكثر",
      fix: "احذف بعضها قبل حفظ طلب آخر.",
    },
    invalid_project_path: {
      what: "هذا المشروع غير صالح",
      fix: "اختر مشروعًا من القائمة.",
    },
  },
};
