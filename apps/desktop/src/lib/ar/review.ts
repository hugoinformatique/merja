import { name as isolate, plural } from "./plural";

const files = (count: number) => plural(count, ["ملف واحد", "ملفان", "ملفات", "ملفًا", "ملف"]);

export const review = {
  open: "المراجعة والإيداع",
  copy: (branch: string) => `مراجعة النسخة ${isolate(branch)}`,
  title: "راجع قبل الإيداع",
  loading: "جارٍ قراءة التعديلات",
  backTo: (name: string) => `العودة إلى ${isolate(name)}`,
  where: (project: string) => `في ${isolate(project)}، على الفرع`,
  detached: (project: string) => `في ${isolate(project)}، دون فرع`,
  again: "إعادة قراءة الملفات",
  working: "الوكيل لا يزال يعمل",
  workingBody: "لن تظهر تعديلاته القادمة هنا إلا بعد إعادة القراءة.",
  unfinished: "هناك دمج لم يكتمل",
  unfinishedBody: "أكمله في الطرفية، أو اطلب ذلك من الوكيل. يمكنك بعدها الإيداع من هنا.",
  clean: "كل شيء مودع",
  cleanBody: "ستظهر التعديلات القادمة هنا.",
  files,
  chosen: (count: number, total: number) =>
    count === total ? files(total) : `${files(count)} من ${total}`,
  all: "تحديد كل الملفات",
  choose: (path: string) => `إيداع ${isolate(path)}`,
  unfold: "توسيع الكل",
  fold: "طي الكل",
  from: (path: string) => `سابقًا: ${isolate(path)}`,
  cut: "القائمة أطول من أن تُعرض كاملة. يمكنك مراجعة الباقي بعد هذا الإيداع الأول.",
  tooBig: "أطول من أن يُعرض هنا. افتحه على الخادم.",
  noPreview: "لا نص لعرضه: الملف فارغ أو ثنائي أو أعيدت تسميته فقط.",
  fix: "طلب تصحيح",
  fixDraft: (path: string) => `في ${isolate(path)}: `,
  message: "رسالة الإيداع",
  example: "ما الذي تغيّره هذه التعديلات",
  save: (count: number) => `إيداع ${plural(count, ["ملف واحد", "ملفين", "ملفات", "ملفًا", "ملف"])}`,
  local: "يبقى الإيداع على الخادم. لا يُرسل شيء إلى GitHub.",
  saved: (hash: string) => `حُفظ في الإيداع ${isolate(hash)}`,
  askFix: "الطلب من الوكيل",
  refusedDraft: (reason: string) =>
    `رفضت فحوصات المشروع الإيداع. أصلح ما يعيقه دون أن تودع:\n\n${isolate(reason)}`,
};
