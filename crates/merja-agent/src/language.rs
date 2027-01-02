//! Langue de ce que l'agent écrit lui-même : consignes données aux outils, messages des commandes, scripts montrés.
//!
//! Chaque app dit la sienne dans `Accept-Language`. La réponse suit la requête ; ce qui s'écrit plus tard, sans
//! requête, suit la dernière app qui a agi. Les erreurs n'en dépendent pas : les apps les traduisent d'après leur code.

use std::path::PathBuf;
use std::sync::atomic::{AtomicU8, Ordering};

use axum::extract::Request;
use axum::http::{HeaderMap, Method, header};
use axum::middleware::Next;
use axum::response::Response;
use serde::{Deserialize, Serialize};

use crate::paths::Paths;
use crate::util::{read_json, write_json};

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Language {
    /// Aussi pour un programme qui ne dit rien : c'était la seule langue de l'agent jusqu'à 1.3.
    #[default]
    Fr,
    En,
}

static LAST: AtomicU8 = AtomicU8::new(0);

tokio::task_local! {
    static ASKED: Language;
}

impl Language {
    /// La première langue de l'en-tête. Une langue que l'agent ne parle pas vaut l'anglais, comme dans les apps.
    fn wanted(headers: &HeaderMap) -> Option<Self> {
        let first =
            headers.get(header::ACCEPT_LANGUAGE)?.to_str().ok()?.split([',', ';']).next()?;
        let tongue = first.trim().split('-').next().filter(|tongue| !tongue.is_empty())?;
        Some(if tongue.eq_ignore_ascii_case("fr") { Self::Fr } else { Self::En })
    }
}

/// Langue de la requête en cours, sinon celle de la dernière app qui a agi.
#[must_use]
pub fn current() -> Language {
    ASKED.try_with(|asked| *asked).unwrap_or(match LAST.load(Ordering::Relaxed) {
        1 => Language::En,
        _ => Language::Fr,
    })
}

/// Un texte fixe, dans toutes les langues. Ce que l'agent relit plus tard se cherche dans `all`, car une
/// conversation garde la langue du jour où il a été écrit.
#[derive(Debug, Clone, Copy)]
pub struct Said {
    pub fr: &'static str,
    pub en: &'static str,
}

impl Said {
    #[must_use]
    pub fn now(&self) -> &'static str {
        match current() {
            Language::Fr => self.fr,
            Language::En => self.en,
        }
    }

    #[must_use]
    pub const fn all(&self) -> [&'static str; 2] {
        [self.fr, self.en]
    }
}

/// Un script à montrer et à lancer : chaque passage `⟦français¦english⟧` y prend la langue courante. Le reste,
/// le code, est le même pour tous, et l'utilisateur ne lit que sa langue.
#[must_use]
pub fn script(template: &str) -> String {
    let language = current();
    let mut parts = template.split('⟦');
    let mut script = parts.next().unwrap_or_default().to_owned();
    for part in parts {
        let (said, rest) = part.split_once('⟧').unwrap_or((part, ""));
        let (fr, en) = said.split_once('¦').unwrap_or((said, said));
        script.push_str(if language == Language::Fr { fr } else { en });
        script.push_str(rest);
    }
    script
}

/// Pour un travail mis de côté (`spawn_blocking`) qui répond encore à la requête en cours : sa langue le suit.
pub fn carried<T>(work: impl FnOnce() -> T) -> impl FnOnce() -> T {
    let asked = ASKED.try_with(|asked| *asked).ok();
    move || match asked {
        Some(language) => ASKED.sync_scope(language, work),
        None => work(),
    }
}

/// `format!` dans la langue courante : `say!(fr: "{count} fichiers", en: "{count} files")`.
#[macro_export]
macro_rules! say {
    (fr: $fr:literal, en: $en:literal $(, $($rest:tt)*)?) => {
        match $crate::language::current() {
            $crate::language::Language::Fr => format!($fr $(, $($rest)*)?),
            $crate::language::Language::En => format!($en $(, $($rest)*)?),
        }
    };
}

fn file(paths: &Paths) -> PathBuf {
    paths.state().join("language.json")
}

/// Au lancement : la langue d'avant le redémarrage.
pub fn restore(paths: &Paths) {
    // Illisible, elle reviendra à la prochaine action d'une app.
    if let Ok(Some(language)) = read_json::<Language>(&file(paths)) {
        LAST.store(language as u8, Ordering::Relaxed);
    }
}

/// Répond dans la langue de la requête. Une action la retient pour la suite ; une lecture, non : deux appareils
/// ouverts dans deux langues se la disputeraient sans cesse.
pub async fn follow(paths: Paths, request: Request, next: Next) -> Response {
    let Some(language) = Language::wanted(request.headers()) else {
        return next.run(request).await;
    };
    if request.method() != Method::GET
        && LAST.swap(language as u8, Ordering::Relaxed) != language as u8
        && let Err(error) = write_json(&file(&paths), &language)
    {
        tracing::warn!(%error, "the language was not saved");
    }
    ASKED.scope(language, next.run(request)).await
}

/// Exécute un essai dans une langue, sans gêner les autres essais.
#[cfg(test)]
pub fn speaking<T>(language: Language, work: impl FnOnce() -> T) -> T {
    ASKED.sync_scope(language, work)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_first_language_of_the_header_counts() {
        let wanted = |value: &str| {
            let mut headers = HeaderMap::new();
            headers.insert(header::ACCEPT_LANGUAGE, value.parse().unwrap());
            Language::wanted(&headers)
        };
        assert_eq!(wanted("fr"), Some(Language::Fr));
        assert_eq!(wanted("fr-CA, en;q=0.8"), Some(Language::Fr));
        assert_eq!(wanted("en-GB;q=0.9, fr"), Some(Language::En));
        assert_eq!(wanted("de"), Some(Language::En));
        assert_eq!(wanted(""), None);
        assert_eq!(Language::wanted(&HeaderMap::new()), None);
    }

    #[test]
    fn a_script_keeps_one_language_and_all_its_code() {
        let template = "say \"⟦Bonjour¦Hello⟧ $1\"\n⟦# un\n# deux¦# one\n# two⟧\nexit 0\n";
        let read = |language| speaking(language, || script(template));
        assert_eq!(read(Language::Fr), "say \"Bonjour $1\"\n# un\n# deux\nexit 0\n");
        assert_eq!(read(Language::En), "say \"Hello $1\"\n# one\n# two\nexit 0\n");
    }

    /// Tout anglais écrit dans les sources et les scripts : aucun accent, signe d'une phrase restée en français.
    #[test]
    fn no_english_text_keeps_a_french_accent() {
        let accented = |text: &str| text.chars().any(|c| "àâäçéèêëîïôöùûüÀÂÇÉÈÊÎÔÛ«»".contains(c));
        let mut folders = vec![PathBuf::from(concat!(env!("CARGO_MANIFEST_DIR"), "/src"))];
        let (mut read, mut wrong) = (0, Vec::new());
        while let Some(folder) = folders.pop() {
            for path in std::fs::read_dir(folder).unwrap().flatten().map(|entry| entry.path()) {
                if path.is_dir() {
                    folders.push(path);
                    continue;
                }
                let name = path.to_string_lossy().into_owned();
                let text = std::fs::read_to_string(&path).unwrap_or_default();
                let english: Vec<&str> = if name.ends_with(".sh") {
                    let marked = text.split('⟦').skip(1);
                    marked
                        .filter_map(|part| part.split_once('¦')?.1.split_once('⟧'))
                        .map(|one| one.0)
                        .collect()
                } else if name.ends_with(".rs") && !name.ends_with("language.rs") {
                    // Un littéral derrière `en:`, guillemets échappés et suites de ligne compris.
                    text.split("en: \"").skip(1).map(literal).collect()
                } else {
                    continue;
                };
                read += english.len();
                wrong.extend(
                    english
                        .into_iter()
                        .filter(|one| accented(one))
                        .map(|one| format!("{name}: {one}")),
                );
            }
        }
        assert!(read > 150, "{read}");
        assert!(wrong.is_empty(), "{wrong:#?}");
    }

    fn literal(rest: &str) -> &str {
        let mut escaped = false;
        let end = rest.find(|c| {
            let end = c == '"' && !escaped;
            escaped = c == '\\' && !escaped;
            end
        });
        &rest[..end.unwrap_or(rest.len())]
    }

    #[test]
    fn a_text_follows_the_language_of_the_request() {
        const HELLO: Said = Said { fr: "Bonjour", en: "Hello" };
        let count = 2;
        let both = || (HELLO.now(), say!(fr: "{count} fichiers", en: "{count} files"));
        assert_eq!(speaking(Language::Fr, both), ("Bonjour", "2 fichiers".to_owned()));
        assert_eq!(speaking(Language::En, both), ("Hello", "2 files".to_owned()));
    }
}
