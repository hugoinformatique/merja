//! Ce que la coque affiche elle-même, hors de la page : menus et icône. Le reste est dans `src/lib/fr` et ses
//! traductions. Une langue sans l'une de ces entrées ne compile pas.

use merja_client::language::Spoken;

pub struct Words {
    #[cfg(target_os = "macos")]
    pub menu: Bar,
    pub open: &'static str,
    #[cfg(windows)]
    pub settings: &'static str,
    #[cfg(windows)]
    pub update: &'static str,
    pub quit: &'static str,
    pub done: &'static str,
    /// Un seul, puis plusieurs : le nombre précède.
    pub working: fn(usize) -> String,
    pub asking: fn(usize) -> String,
}

/// Barre de menus du Mac, avec les mots que macOS emploie lui-même dans cette langue.
#[cfg(target_os = "macos")]
pub struct Bar {
    pub about: &'static str,
    pub update: &'static str,
    pub settings: &'static str,
    pub hide: &'static str,
    pub hide_others: &'static str,
    pub show_all: &'static str,
    pub quit: &'static str,
    pub session: &'static str,
    pub new_session: &'static str,
    pub new_terminal: &'static str,
    pub close: &'static str,
    pub edit: &'static str,
    pub undo: &'static str,
    pub redo: &'static str,
    pub cut: &'static str,
    pub copy: &'static str,
    pub paste: &'static str,
    pub select_all: &'static str,
    pub find: &'static str,
    pub view: &'static str,
    pub palette: &'static str,
    pub mode: &'static str,
    pub sidebar: &'static str,
    pub inspector: &'static str,
    pub fullscreen: &'static str,
    pub window: &'static str,
    pub minimize: &'static str,
    pub zoom: &'static str,
    pub previous: &'static str,
    pub next: &'static str,
}

const FR: Words = Words {
    #[cfg(target_os = "macos")]
    menu: Bar {
        about: "À propos de Merja",
        update: "Rechercher une mise à jour…",
        settings: "Réglages…",
        hide: "Masquer Merja",
        hide_others: "Masquer les autres",
        show_all: "Tout afficher",
        quit: "Quitter Merja",
        session: "Session",
        new_session: "Nouvelle session…",
        new_terminal: "Nouveau terminal",
        close: "Fermer l’onglet",
        edit: "Édition",
        undo: "Annuler",
        redo: "Rétablir",
        cut: "Couper",
        copy: "Copier",
        paste: "Coller",
        select_all: "Tout sélectionner",
        find: "Rechercher dans la session",
        view: "Présentation",
        palette: "Aller à…",
        mode: "Passer du chat au terminal",
        sidebar: "Barre latérale",
        inspector: "Modifications du projet",
        fullscreen: "Plein écran",
        window: "Fenêtre",
        minimize: "Placer dans le Dock",
        zoom: "Réduire ou agrandir",
        previous: "Onglet précédent",
        next: "Onglet suivant",
    },
    open: "Ouvrir Merja",
    #[cfg(windows)]
    settings: "Réglages",
    #[cfg(windows)]
    update: "Rechercher une mise à jour",
    quit: "Quitter Merja",
    done: "Merja : travail terminé",
    working: |count| match count {
        1 => "Merja : un agent au travail".to_owned(),
        _ => format!("Merja : {count} agents au travail"),
    },
    asking: |count| match count {
        1 => "Merja : une réponse attendue".to_owned(),
        _ => format!("Merja : {count} réponses attendues"),
    },
};

const EN: Words = Words {
    #[cfg(target_os = "macos")]
    menu: Bar {
        about: "About Merja",
        update: "Check for Updates…",
        settings: "Settings…",
        hide: "Hide Merja",
        hide_others: "Hide Others",
        show_all: "Show All",
        quit: "Quit Merja",
        session: "Session",
        new_session: "New Session…",
        new_terminal: "New Terminal",
        close: "Close Tab",
        edit: "Edit",
        undo: "Undo",
        redo: "Redo",
        cut: "Cut",
        copy: "Copy",
        paste: "Paste",
        select_all: "Select All",
        find: "Find in Session",
        view: "View",
        palette: "Go to…",
        mode: "Switch Between Chat and Terminal",
        sidebar: "Sidebar",
        inspector: "Project Changes",
        fullscreen: "Full Screen",
        window: "Window",
        minimize: "Minimize",
        zoom: "Zoom",
        previous: "Previous Tab",
        next: "Next Tab",
    },
    open: "Open Merja",
    #[cfg(windows)]
    settings: "Settings",
    #[cfg(windows)]
    update: "Check for updates",
    quit: "Quit Merja",
    done: "Merja: work finished",
    working: |count| match count {
        1 => "Merja: one agent at work".to_owned(),
        _ => format!("Merja: {count} agents at work"),
    },
    asking: |count| match count {
        1 => "Merja: one answer needed".to_owned(),
        _ => format!("Merja: {count} answers needed"),
    },
};

// Le nombre change la forme du nom : un, deux, de trois à dix, puis au-delà. Les chiffres restent ceux de l'app.
const AR: Words = Words {
    #[cfg(target_os = "macos")]
    menu: Bar {
        about: "حول Merja",
        update: "البحث عن تحديث…",
        settings: "الإعدادات…",
        hide: "إخفاء Merja",
        hide_others: "إخفاء الآخرين",
        show_all: "إظهار الكل",
        quit: "إنهاء Merja",
        session: "الجلسة",
        new_session: "جلسة جديدة…",
        new_terminal: "طرفية جديدة",
        close: "إغلاق علامة التبويب",
        edit: "تحرير",
        undo: "تراجع",
        redo: "إعادة",
        cut: "قص",
        copy: "نسخ",
        paste: "لصق",
        select_all: "تحديد الكل",
        find: "بحث في الجلسة",
        view: "عرض",
        palette: "الانتقال إلى…",
        mode: "التبديل بين المحادثة والطرفية",
        sidebar: "الشريط الجانبي",
        inspector: "تغييرات المشروع",
        fullscreen: "ملء الشاشة",
        window: "نافذة",
        minimize: "تصغير",
        zoom: "تكبير/تصغير",
        previous: "علامة التبويب السابقة",
        next: "علامة التبويب التالية",
    },
    open: "فتح Merja",
    #[cfg(windows)]
    settings: "الإعدادات",
    #[cfg(windows)]
    update: "البحث عن تحديث",
    quit: "إنهاء Merja",
    done: "Merja: انتهى العمل",
    working: |count| match (count, count % 100) {
        (1, _) => "Merja: وكيل واحد يعمل".to_owned(),
        (2, _) => "Merja: وكيلان يعملان".to_owned(),
        (_, 3..=10) => format!("Merja: {count} وكلاء يعملون"),
        (_, 11..) => format!("Merja: {count} وكيلًا يعملون"),
        _ => format!("Merja: {count} وكيل يعملون"),
    },
    asking: |count| match (count, count % 100) {
        (1, _) => "Merja: رد واحد مطلوب".to_owned(),
        (2, _) => "Merja: ردّان مطلوبان".to_owned(),
        (_, 3..=10) => format!("Merja: {count} ردود مطلوبة"),
        (_, 11..) => format!("Merja: {count} ردًا مطلوبًا"),
        _ => format!("Merja: {count} رد مطلوب"),
    },
};

pub const fn of(spoken: Spoken) -> &'static Words {
    match spoken {
        Spoken::Fr => &FR,
        Spoken::En => &EN,
        Spoken::Ar => &AR,
    }
}
