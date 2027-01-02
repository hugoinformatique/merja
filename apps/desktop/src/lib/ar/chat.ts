import { name as isolate, plural } from "./plural";

type Action =
  | "command"
  | "read"
  | "edit"
  | "search"
  | "web"
  | "agent"
  | "tasks"
  | "question"
  | "plan"
  | "mcp"
  | "other";

export const chat = {
  thread: "المحادثة",
  agentThread: (name: string) => `محادثة الوكيل الفرعي ${isolate(name)}`,
  earlier: "عرض الرسائل الأقدم",
  loading: "جارٍ قراءة المحادثة",
  emptyTitle: (tool: string) => `${isolate(tool)} يصغي إليك`,
  emptyBody: "صف ما تريد فعله. اكتب / لعرض أوامره.",
  newMessages: "العودة إلى الأسفل",
  you: "أنت",
  images: (count: number) =>
    plural(count, ["صورة مرفقة واحدة", "صورتان مرفقتان", "صور مرفقة", "صورة مرفقة", "صورة مرفقة"]),
  waiting: "أُرسلت، وستُقرأ في الخطوة التالية",
  working: (tool: string) => `${isolate(tool)} يعمل`,
  answering: "بانتظار ردّك",

  actions: {
    command: "أمر",
    read: "قراءة",
    edit: "تعديل",
    search: "بحث",
    web: "صفحة ويب",
    agent: "وكيل فرعي",
    tasks: "قائمة المهام",
    question: "سؤال",
    plan: "خطة",
    mcp: "أداة MCP",
    other: "أداة",
  } satisfies Record<Action, string>,
  states: {
    running: "قيد التنفيذ",
    done: "انتهى",
    failed: "فشل",
    denied: "مرفوض",
    stopped: "متوقف",
  },
  reasoning: "التفكير",
  steps: (count: number) => plural(count, ["خطوة واحدة", "خطوتان", "خطوات", "خطوة", "خطوة"]),
  files: (count: number) =>
    plural(count, ["ملف معدّل واحد", "ملفان معدّلان", "ملفات معدّلة", "ملفًا معدّلًا", "ملف معدّل"]),
  failedSteps: (count: number) =>
    plural(count, ["إخفاق واحد", "إخفاقان", "إخفاقات", "إخفاقًا", "إخفاق"]),
  tasks: (done: number, total: number) => `${done} من ${total}`,
  taskStates: { pending: "لم تبدأ", active: "قيد التنفيذ", done: "انتهت" },
  truncated: "البقية معروضة في الطرفية",
  /** Une image d'un texte, montrée comme un lien. GitHub nomme “ image ” celles qui n'ont pas de nom. */
  image: (name: string) =>
    /^(image)?$/i.test(name.trim()) ? "صورة" : `صورة: ${isolate(name.trim())}`,
  noAnswer: "بلا إجابة",
  lines: (added: number, removed: number) =>
    `${plural(added, ["سطر مضاف واحد", "سطران مضافان", "أسطر مضافة", "سطرًا مضافًا", "سطر مضاف"])}، ${plural(removed, ["سطر محذوف واحد", "سطران محذوفان", "أسطر محذوفة", "سطرًا محذوفًا", "سطر محذوف"])}`,

  notices: {
    command: "أمر",
    output: "ناتج الأمر",
    compacted: "لُخّصت المحادثة لإفساح مساحة في السياق",
    interrupted: "أُوقف بناءً على طلبك",
    error: "أبلغت الأداة عن خطأ",
  },

  weight: {
    title: "حجم المحادثة",
    pill: (tokens: string) => `${isolate(tokens)} رمز لكل رسالة`,
    warm: (tokens: string) =>
      `المحادثة طويلة: مع كل رسالة يعيد الوكيل قراءة ${isolate(tokens)} رمز.`,
    cold: (tokens: string) =>
      `انتهت صلاحية الذاكرة المؤقتة خلال التوقف: ستجعل الرسالة التالية الوكيل يعيد قراءة ${isolate(tokens)} رمز بالسعر الكامل.`,
    clear: {
      title: "البدء من جديد",
      body: "لموضوع جديد. تجد المحادثة القديمة عبر \u2068/resume\u2069.",
    },
    compact: {
      title: "التلخيص والمتابعة",
      body: "للموضوع نفسه. يحتفظ الوكيل بالأهم.",
    },
    busy: "يتاح فور انتهاء الوكيل.",
  },
  recap: {
    title: "ملخص المتابعة",
    offer: {
      title: "المتابعة في جلسة جديدة",
      body: "يلخّص الوكيل العمل، فتراجعه، ثم تكمل جلسة جديدة.",
    },
    writing: "الوكيل يكتب ملخص المتابعة…",
    later: "سيكتب الوكيل ملخص المتابعة فور انتهائه.",
    ready: "ملخص المتابعة جاهز للمراجعة",
    review: "مراجعة",
    forget: "تجاهل الملخص",
    failed: "تعذّرت كتابة ملخص المتابعة",
    without: "إعداده دون الوكيل",
    reviewTitle: "راجع ملخص المتابعة",
    field: "نص الملخص",
    byMerja: "أعدّ Merja هذا الملخص من المحادثة دون الوكيل. أكمله إن لزم.",
    tool: "الفتح باستخدام",
    sentTo: (name: string) => `سيُرسل هذا النص إلى ${isolate(name)}.`,
    limited: "بلغ هذا الحساب حدّه",
    spare: (name: string) => `${isolate(name)} متاح.`,
    take: "اختياره",
    folder: "المجلد نفسه:",
    untouched: "تبقى المحادثة القديمة كما هي.",
    from: (name: string) => `تتمة “${isolate(name)}”`,
    into: (name: string) => `استُكملت في “${isolate(name)}”`,
  },

  proofs: {
    title: "الفحوصات منذ آخر تعديل",
    spoken: (said: string[]) => `دليل الإنجاز: ${said.map(isolate).join("، ")}`,
    run: "تشغيل الفحوصات",
    kinds: {
      tests: { name: "الاختبارات", partly: "نجح جزء من الاختبارات" },
      types: { name: "الأنواع", partly: "نجح جزء من فحص الأنواع" },
      lint: { name: "Lint", partly: "نجح Lint جزئيًا" },
      build: { name: "البناء", partly: "نجح البناء جزئيًا" },
    },
    otherKind: { name: "الفحص", partly: "نجح الفحص جزئيًا" },
    /** Singulier, puis pluriel. */
    states: {
      passed: ["ناجح", "ناجحة"],
      failed: ["فاشل", "فاشلة"],
      not_run: ["لم يشغّل", "لم تشغّل"],
      unconfirmed: ["غير مؤكد", "غير مؤكدة"],
      running: ["قيد التشغيل", "قيد التشغيل"],
      stale: ["يلزم تشغيله من جديد", "يلزم تشغيلها من جديد"],
    },
    counts: {
      passed: (count: number) => plural(count, ["ناجح واحد", "ناجحان", "ناجحة", "ناجحًا", "ناجح"]),
      failed: (count: number) => plural(count, ["فاشل واحد", "فاشلان", "فاشلة", "فاشلًا", "فاشل"]),
      skipped: (count: number) =>
        plural(count, ["متخطّى واحد", "متخطّيان", "متخطّاة", "متخطًّى", "متخطّى"]),
    },
    stale: "تغيّرت الشيفرة بعده",
    unproven: "شُغّل، لكن لا شيء يثبت نتيجته",
    maybe: "ربما شغّله سكربت أو وكيل فرعي",
    unknown: "حدّث Merja لقراءة هذه النتيجة",
  },

  topic: {
    title: "هذا الطلب في موضوع آخر",
    open: "فتح جلسة جديدة",
    stay: "المتابعة هنا",
    more: "عرض الكل",
    less: "عرض أقل",
  },

  composer: {
    label: (tool: string) => `رسالة إلى ${isolate(tool)}`,
    placeholder: (tool: string) => `اكتب إلى ${isolate(tool)}`,
    send: "إرسال",
    stop: "إيقاف",
    commands: "الأوامر",
    noCommand: "لا أمر بهذا الاسم",
    inTerminal: "في الطرفية",
    blocked: "أجب أولًا عن السؤال أعلاه",
    offline: "غير متصل. تبقى رسالتك هنا.",
    attach: "إرفاق صورة",
    images: "الصور المراد إرسالها",
    image: (index: number) => `الصورة ${index}`,
    removeImage: (index: number) => `إزالة الصورة ${index}`,
    attachFile: "إرفاق ملف",
    files: "المرفقات",
    file: "ملف",
    sending: "جارٍ الإرسال",
    extracted: "استُخرج النص",
    scanned: "لا نص لاستخراجه، لذا يُرسل الأصل",
    removeFile: (name: string) => `إزالة ${isolate(name)}`,
  },

  /** Ce que Merja surveille. Chaque phrase encadre sa cible, seule à pouvoir être coupée. */
  waits: {
    title: "في الانتظار",
    cancel: "إيقاف الانتظار",
    checks: ["بانتظار انتهاء فحوصات طلب السحب \u2068", "\u2069"] as const,
    port: ["بانتظار استجابة المنفذ \u2068", "\u2069"] as const,
    session: ["بانتظار انتهاء “\u2068", "\u2069”"] as const,
    command: ["بانتظار انتهاء “\u2068", "\u2069”"] as const,
    unknown: "بانتظار إشارة",
    /** “ until at 18:40 ” ne se dit pas. */
    until: (when: string) => `، حتى ${when}`,
  },
  queue: {
    title: "التالي",
    add: "إضافة إلى التالي",
    next: (tool: string) => `يُرسل حين ينتهي ${isolate(tool)}`,
    limit: (at: string | undefined) =>
      at ? `بلغ الحساب الحد، والاستئناف ${at}` : "بلغ الحساب الحد، والاستئناف عند عودته",
    holds: {
      paused: "التالي موقوف مؤقتًا",
      closed: "التالي ينتظر إعادة فتح الجلسة",
      question: "التالي ينتظر ردّك",
      failed: "آخر إرسال غير مؤكد: تحقق من المحادثة ثم استأنف",
    },
    pause: "إيقاف مؤقت",
    resume: "استئناف",
    resumed: "استئناف العمل المتوقف",
    recap: "كتابة ملخص المتابعة",
    edit: "تعديل",
    sendNow: "إرسال الآن",
    remove: "إزالة من التالي",
    images: (count: number) => plural(count, ["صورة واحدة", "صورتان", "صور", "صورة", "صورة"]),
    files: (count: number) => plural(count, ["ملف واحد", "ملفان", "ملفات", "ملفًا", "ملف"]),
    attachments: (count: number) =>
      plural(count, ["مرفق واحد", "مرفقان", "مرفقات", "مرفقًا", "مرفق"]),
    reached: "بلغ الحساب حدّه",
    comeBack: "الاستئناف عند عودة الحساب",
    comeBackAt: (at: string) => `الاستئناف ${at}`,
  },

  request: {
    elsewhere: "يجب حسمه في الطرفية",
    elsewhereBody: "لا يستطيع Merja الرد على هذا الطلب من هنا.",
    inTerminal: "الرد في الطرفية",
    position: (at: number, total: number) => `${at} من ${total}`,
    approve: {
      command: "تشغيل هذا الأمر؟",
      read: "قراءة هذا الملف؟",
      edit: "تطبيق هذا التعديل؟",
      search: "إجراء هذا البحث؟",
      web: "فتح هذه الصفحة؟",
      agent: "تشغيل هذا الوكيل الفرعي؟",
      tasks: "تعديل قائمة المهام؟",
      question: "السماح بهذا السؤال؟",
      plan: "اتباع هذه الخطة؟",
      mcp: "استخدام أداة MCP هذه؟",
      other: "استخدام هذه الأداة؟",
    } satisfies Record<Action, string>,
    from: (agent: string) => `بطلب من الوكيل الفرعي ${isolate(agent)}`,
    effects: {
      allow_once: "سماح",
      allow_session: "السماح في هذه الجلسة",
      allow_always: "السماح دائمًا",
      accept_edits: "السماح بكل التعديلات",
      deny: "رفض",
    },
    planEffects: {
      allow_once: "اتباع هذه الخطة",
      allow_session: "اتباع هذه الخطة",
      allow_always: "اتباع هذه الخطة",
      accept_edits: "اتباعها دون سؤال جديد",
      deny: "مواصلة النقاش",
    },
    planTitle: "الخطة المقترحة",
    folderTitle: "العمل في هذا المجلد؟",
    folderBody: (tool: string) =>
      `سيتمكن ${isolate(tool)} من قراءة الملفات فيه وتعديلها. قد يحتوي المجلد أيضًا على إعدادات تشغّل شيفرة: لا توافق إلا على المجلدات التي تعرفها.`,
    folderEffects: {
      allow_once: "الموافقة على هذا المجلد",
      allow_session: "الموافقة على هذا المجلد",
      allow_always: "الموافقة على كل المجلدات",
      accept_edits: "الموافقة على هذا المجلد",
      deny: "عدم الفتح",
    },
    scope: (scope: string) => `ينطبق على ${isolate(scope)}`,
    instead: "ما العمل بدلًا من ذلك؟ اختياري",
    several: "يمكن اختيار أكثر من إجابة",
    other: "إجابة أخرى",
    otherHint: "اكتب إجابة أخرى",
    secret: "إجابة مخفية",
    next: "التالي",
    previous: "السابق",
    submit: "إرسال الإجابة",
    skip: "عدم الإجابة",
    closed: "سبق الرد، من هنا أو من الطرفية",
  },

  agents: {
    title: "الوكلاء الفرعيون",
    count: (count: number) =>
      plural(count, [
        "وكيل فرعي واحد",
        "وكيلان فرعيان",
        "وكلاء فرعيين",
        "وكيلًا فرعيًا",
        "وكيل فرعي",
      ]),
    active: (count: number) =>
      plural(count, [
        "وكيل فرعي واحد يعمل",
        "وكيلان فرعيان يعملان",
        "وكلاء فرعيين يعملون",
        "وكيلًا فرعيًا يعمل",
        "وكيل فرعي يعمل",
      ]),
    open: (name: string) => `عرض محادثة ${isolate(name)}`,
    back: "العودة إلى المحادثة",
    unnamed: "وكيل فرعي",
    self: "الوكيل الفرعي",
    others: (count: number) => plural(count, ["1 آخر", "2 آخران", "آخرين", "آخر", "آخر"]),
    tokens: (count: string) => `${isolate(count)} رمز`,
    empty: "لم يكتب هذا الوكيل الفرعي شيئًا بعد",
  },

  status: {
    startingTitle: (tool: string) => `${isolate(tool)} ليس جاهزًا بعد`,
    startingBody: "ربما ينتظر ردًا في الطرفية: الموافقة على المجلد أو تسجيل الدخول إلى الحساب.",
    readOnlyTitle: "الأسئلة والأذونات في الطرفية",
    readOnlyBody: "فُتحت هذه الجلسة قبل وصول المحادثة. في الجلسات القادمة ستجيب عنها من هنا.",
    tooOldTitle: (tool: string) => `هذا الإصدار من ${isolate(tool)} لا يدعم المحادثة`,
    tooOldBody: "حدّث الأداة من الإعدادات، أو تابع في الطرفية.",
    closedTitle: (tool: string) => `${isolate(tool)} مغلق`,
    closedBody: "تبقى المحادثة قابلة للقراءة. أعد فتح الجلسة لمتابعتها.",
    interruptedTitle: "الجلسة متوقفة",
    interruptedBody: "أعد فتحها لمتابعة المحادثة.",
    agentTooOldTitle: "المحادثة تتطلب أحدث إصدار من الوكيل",
    agentTooOldBody: "حدّث الوكيل من الإعدادات، أو تابع في الطرفية.",
    openTerminal: "فتح الطرفية",
  },
};
