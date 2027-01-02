# Languages

[Français](../fr/langues.md) · [Index](README.md)

Merja speaks French, English and Arabic. French is written first; every other language must provide the same entries.

## Which language is shown

- **Mac and Windows**: the system's language. **Settings → Language** changes it, menus included.
- **iPhone, iPad, Apple Watch**: the device's language. iOS lets you change it for Merja alone, in its own settings.
- A system in any other language gets English.
- **Linux agent**: French or English. For an app in Arabic it answers in English: most terminals do not draw Arabic properly.

## Where the words are

| Part | Files |
| --- | --- |
| Mac and Windows | `apps/desktop/src/lib/fr`, and `en`, `ar` beside it |
| Menus and menu bar icon | `apps/desktop/src-tauri/src/words.rs`, `locales/` for the microphone |
| iPhone, widgets, watch | `tr("…")` in the code; translations in `apps/ios/MerjaKit/Sources/MerjaKit/Resources` |
| What iOS reads itself: Siri, permissions, notification fallbacks | `.xcstrings` catalogs |

Never write a sentence in a component. Never build one by gluing pieces together: word order changes between languages,
so the whole sentence goes in the catalog, as a function when it takes a value. Plurals belong to each language.

Some words are not interface and must not change: what the agent writes in a file or a conversation, and what an older
version reads back.

## Writing in English

- Address the reader as "you". Short sentences, plain words, no jargon the French does not have.
- Say what happened, then what to do. Never soften or add a fact: the English says what the French says.
- Buttons start with a verb: "Add a server". Sentence case everywhere, except Mac menus, which use title case.
- No full stop in titles and buttons. No em dash. No exclamation mark. American spelling. Curly quotes and apostrophes.
- "Sign in" for accounts, "connect" for servers. "Can't" and "don't" are fine, "we" is not: Merja is "Merja".

## Writing in Arabic

- Modern standard Arabic, short and plain, as in the apps of a phone. Masculine singular when the reader is addressed.
- Buttons and menu entries are verbal nouns: « إضافة خادم », « حذف », « إلغاء ». Instructions are imperatives: « اختر مجلدًا ».
- Arabic punctuation: « ، » « ؛ » « ؟ ». No full stop in titles and buttons, no dash, no exclamation mark. No vowel marks, except the
  tanwin and the shadda that lift a doubt.
- Digits 0 to 9. Names of products, commands, files and protocols stay in Latin letters: Claude Code, GitHub, SSH, VPS.
- A name, a path or a command placed in a sentence goes through `name()`: without it, its slashes and dots jump to the other side.
- A count goes through `plural()`, which takes the five forms: « جلسة واحدة », « جلستان », « 3 جلسات », « 11 جلسة », « 100 جلسة ».
- In the code, `margin-inline-start` rather than `margin-left`, and `directed.tsx` for an icon that shows a side.
  Code, paths and terminals stay left to right.

## Glossary

| French | English | Arabic |
| --- | --- | --- |
| À répondre, réponse attendue | Needs an answer | بانتظار ردّك |
| Au travail, travaille | Working | يعمل |
| Terminé | Done | انتهى |
| Au repos | Idle | خامل |
| Interrompue | Interrupted | متوقفة |
| Hors ligne, liaison | Offline, connection | غير متصل، الاتصال |
| Session, terminal, chat | Session, terminal, chat | جلسة، طرفية، محادثة |
| Demande (à une IA) | Request | طلب |
| Demandes enregistrées | Saved requests | الطلبات المحفوظة |
| À la suite, mettre à la suite | Up next, add to up next | التالي، إضافة إلى التالي |
| Reprendra seul | Will resume by itself | سيُستأنف تلقائيًا |
| Continuer dans une nouvelle session | Carry on in a new session | المتابعة في جلسة جديدة |
| La reprise (texte) | Recap | ملخص المتابعة |
| Retour en arrière | Rewind | الرجوع إلى نقطة سابقة |
| Revenir à cet état | Restore this state | استعادة هذه الحالة |
| Relire et enregistrer | Review and commit | المراجعة والإيداع |
| Enregistrer (Git) | Commit | إيداع |
| Branche | Branch | فرع |
| Pull request | Pull request | طلب سحب |
| Relecture (GitHub) | Review | مراجعة |
| Tickets | Issues | المشكلات |
| Fusionner | Merge | دمج |
| Contrôles | Checks | الفحوصات |
| Dans une copie | In a copy | في نسخة منفصلة |
| En équipe | As a team | كفريق |
| Agent | Agent | وكيل، وكلاء |
| Agent responsable, membre | Lead agent, member | الوكيل المسؤول، عضو |
| Sous-agent | Subagent | وكيل فرعي |
| Tâches programmées | Scheduled tasks | المهام المجدولة |
| Résumé du jour | Daily summary | ملخص اليوم |
| Mains libres | Hands-free | دون استخدام اليدين |
| Dictée, dicter | Dictation, dictate | الإملاء، إملاء |
| Consommation | Usage | الاستخدام |
| Limite de 5 heures, de la semaine | 5-hour limit, weekly limit | حد الخمس ساعات، الحد الأسبوعي |
| Jetons | Tokens | رموز |
| Compte | Account | الحساب |
| Outil IA | AI tool | أداة ذكاء اصطناعي |
| Modèle | Model | النموذج |
| Réflexion, effort | Reasoning, effort | التفكير، مستوى الجهد |
| Mode (chat) | Mode | الوضع |
| Consignes | Instructions | التعليمات |
| Skills | Skills | المهارات |
| Apps en développement | Apps in development | التطبيقات قيد التطوير |
| État des services | Service status | حالة الخدمات |
| Serveur | Server | الخادم |
| Protection du serveur | Server protection | حماية الخادم |
| Appareils reliés | Connected devices | الأجهزة المرتبطة |
| Dossier, projet | Folder, project | المجلد، المشروع |
| Nouveautés | What's new | ما الجديد |
| Réglages | Settings | الإعدادات |
| Se connecter (compte) | Sign in | تسجيل الدخول |
| Installer, mettre à jour | Install, update | تثبيت، تحديث |
| le Trousseau, le Gestionnaire d'identification | Keychain, Credential Manager | سلسلة المفاتيح، إدارة بيانات الاعتماد |
| barre de menus, zone de notification | menu bar, notification area | شريط القوائم، منطقة الإعلام |
