//! Fichiers joints à un message, de tout type. L'app les dépose ici, puis le chemin de chacun est
//! ajouté au message : l'outil les lit comme n'importe quel fichier du serveur.
//!
//! Chaque fichier a son dossier, nommé par son identifiant : le nom d'origine, que l'outil voit,
//! reste intact sans que deux envois ne s'écrasent.

use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

use bytes::Bytes;
use futures_util::{Stream, StreamExt};
use merja_protocol::chat::{FileText, SavedFile};
use tokio::io::AsyncWriteExt;

use crate::error::{ApiError, ApiResult};
use crate::language::Said;
use crate::paths::Paths;
use crate::pdf;
use crate::util::{create_private_dir, random_hex};

/// Écrit après le chemin d'un PDF dont le texte précède : sans cela, l'outil ouvre les deux. Les apps
/// le retirent du nom qu'elles montrent.
pub const ORIGINAL: Said = Said {
    fr: " (original, seulement si le texte ne suffit pas)",
    en: " (original, only if the text is not enough)",
};
/// De même après un PDF sans texte.
pub const UNREAD: Said = Said {
    fr: " (aucun texte à extraire, à ouvrir tel quel)",
    en: " (no text to extract, open it as is)",
};
pub const MAX_FILE: u64 = 100 << 20;
/// Total gardé pour une session.
pub const MAX_SESSION: u64 = 1 << 30;
pub const MAX_PER_MESSAGE: usize = 10;
const MAX_NAME: usize = 120;
const KEPT: Duration = Duration::from_secs(7 * 24 * 3600);
/// Un dossier vide plus récent attend peut-être encore son fichier.
const SETTLED: Duration = Duration::from_secs(60);
/// Envoi en cours. Aucun nom nettoyé ne commence par un point : il ne peut pas être confondu.
const PARTIAL: &str = ".part";

#[derive(Debug, Clone, Copy)]
pub struct Limits {
    pub file: u64,
    pub session: u64,
}

pub const LIMITS: Limits = Limits { file: MAX_FILE, session: MAX_SESSION };

fn root(paths: &Paths) -> PathBuf {
    paths.state().join("files")
}

/// Dossier des fichiers d'une session.
#[must_use]
pub fn folder(paths: &Paths, session: &str) -> PathBuf {
    root(paths).join(session)
}

#[must_use]
pub fn too_large() -> ApiError {
    let status = axum::http::StatusCode::PAYLOAD_TOO_LARGE;
    ApiError::new(status, "file_too_large", "a file cannot exceed 100 MB")
}

fn full() -> ApiError {
    ApiError::conflict("session_files_full", "this session already holds too many files")
}

/// Ni chemin, ni caractère invisible, ni nom caché ou pris pour une option.
fn clean(name: &str) -> String {
    let last = name.rsplit(['/', '\\']).next().unwrap_or_default();
    let hidden = |c: char| {
        c.is_control()
            || matches!(c, '\u{200b}'..='\u{200f}' | '\u{2028}'..='\u{202e}' | '\u{2066}'..='\u{2069}' | '\u{feff}')
    };
    let mut kept: String = last.chars().filter(|c| !hidden(*c)).collect();
    while kept.contains("..") {
        kept = kept.replace("..", ".");
    }
    let kept = kept.trim_start_matches(|c: char| c == '.' || c == '-' || c.is_whitespace());
    let kept = shorten(kept.trim_end());
    if kept.is_empty() { "fichier".to_owned() } else { kept }
}

/// Raccourcit en gardant l'extension, qui dit à l'outil ce qu'est le fichier.
fn shorten(name: &str) -> String {
    if name.len() <= MAX_NAME {
        return name.to_owned();
    }
    let extension = name.rfind('.').map(|at| &name[at..]).filter(|end| end.len() <= 20);
    let extension = extension.unwrap_or_default();
    let stem = &name[..name.len() - extension.len()];
    let (stem, _) = crate::util::cut(stem, MAX_NAME - extension.len());
    format!("{}{extension}", stem.trim_end_matches('.'))
}

/// Efface le dossier d'un envoi qui n'est pas allé au bout, y compris si la requête est abandonnée.
struct Discard(Option<PathBuf>);

impl Drop for Discard {
    fn drop(&mut self) {
        if let Some(folder) = self.0.take() {
            let _ = std::fs::remove_dir_all(folder);
        }
    }
}

/// Octets gardés pour une session, envois en cours compris.
fn used(folder: &Path) -> u64 {
    let files = std::fs::read_dir(folder).into_iter().flatten().flatten();
    files
        .flat_map(|one| std::fs::read_dir(one.path()).into_iter().flatten().flatten())
        .filter_map(|file| file.metadata().ok())
        .map(|data| data.len())
        .sum()
}

/// Écrit le corps au fil de l'eau. `session` vient d'une session connue : elle ne sort pas du dossier.
pub async fn save<S, E>(
    paths: &Paths,
    session: &str,
    name: &str,
    mut body: S,
    limits: Limits,
) -> ApiResult<SavedFile>
where
    S: Stream<Item = Result<Bytes, E>> + Unpin,
{
    let failed = |error| ApiError::internal("the file could not be saved", error);
    let name = clean(name);
    let id = random_hex(16).map_err(failed)?;
    let kept = folder(paths, session);
    let before = used(&kept);
    if before >= limits.session {
        return Err(full());
    }
    let folder = kept.join(&id);
    create_private_dir(&folder).map_err(failed)?;
    let mut discard = Discard(Some(folder.clone()));
    let partial = folder.join(PARTIAL);
    let mut options = tokio::fs::OpenOptions::new();
    let mut file =
        options.write(true).create_new(true).mode(0o600).open(&partial).await.map_err(failed)?;
    let mut size = 0_u64;
    while let Some(chunk) = body.next().await {
        let chunk = chunk.map_err(|_| {
            ApiError::new(
                axum::http::StatusCode::BAD_REQUEST,
                "upload_interrupted",
                "the file did not arrive entirely",
            )
        })?;
        size += chunk.len() as u64;
        if size > limits.file {
            return Err(too_large());
        }
        if before + size > limits.session {
            return Err(full());
        }
        file.write_all(&chunk).await.map_err(failed)?;
    }
    file.sync_all().await.map_err(failed)?;
    // Des envois simultanés se sont peut-être partagé la même place libre.
    if used(&kept) > limits.session {
        return Err(full());
    }
    let original = folder.join(&name);
    tokio::fs::rename(&partial, &original).await.map_err(failed)?;
    discard.0 = None;
    let mut text = None;
    if pdf::is_pdf(&original) {
        pdf::start(paths.binary(), original.clone());
        pdf::wait(&original, pdf::ON_UPLOAD).await;
        text = pdf::state(&original);
    }
    Ok(SavedFile { id, name, size, text })
}

/// Chemins des fichiers d'un message, dans l'ordre.
pub fn find(paths: &Paths, session: &str, ids: &[String]) -> ApiResult<Vec<String>> {
    if ids.len() > MAX_PER_MESSAGE {
        return Err(ApiError::invalid("too_many_files", "a message carries 10 files at most"));
    }
    let kept = folder(paths, session);
    ids.iter()
        .map(|id| {
            let plain = !id.is_empty() && id.bytes().all(|byte| byte.is_ascii_hexdigit());
            let held = plain.then(|| std::fs::read_dir(kept.join(id)).ok()).flatten();
            held.into_iter()
                .flatten()
                .flatten()
                .filter(|file| !file.file_name().as_encoded_bytes().starts_with(b"."))
                // Le texte que nous avons écrit à côté porte un nom plus long que l'original.
                .min_by_key(|file| file.file_name().len())
                .map(|file| file.path().to_string_lossy().into_owned())
                .ok_or_else(|| ApiError::not_found("file_not_found", "this file is no longer here"))
        })
        .collect()
}

/// Laisse finir l'extraction des PDF d'un message qui part, sans jamais le retenir plus longtemps.
pub async fn settle(paths: &Paths, session: &str, ids: &[String]) {
    let Ok(originals) = find(paths, session, ids) else { return };
    let until = tokio::time::Instant::now() + pdf::ON_SEND;
    for original in originals {
        let left = until.saturating_duration_since(tokio::time::Instant::now());
        pdf::wait(Path::new(&original), left).await;
    }
}

/// Le message tel que l'outil le reçoit : le texte, puis un chemin par ligne. Un PDF dont le texte a
/// été tiré en donne deux, ce texte puis l'original.
pub fn attach(paths: &Paths, session: &str, text: &str, ids: &[String]) -> ApiResult<String> {
    if ids.is_empty() {
        return Ok(text.to_owned());
    }
    let mut listed = Vec::new();
    for original in find(paths, session, ids)? {
        let path = Path::new(&original);
        listed.push(match pdf::state(path) {
            Some(FileText::Extracted) => {
                let text = pdf::beside(path);
                format!("{}\n{original}{}", text.display(), ORIGINAL.now())
            }
            Some(FileText::Missing) => format!("{original}{}", UNREAD.now()),
            None => original,
        });
    }
    let text = text.trim_end();
    // Un message qui commencerait par « / » serait pris pour une commande.
    let lead = match (text.is_empty(), ids.len()) {
        (false, _) => text,
        (true, 1) => Said { fr: "Fichier joint :", en: "Attached file:" }.now(),
        (true, _) => Said { fr: "Fichiers joints :", en: "Attached files:" }.now(),
    };
    Ok(format!("{lead}\n{}", listed.join("\n")))
}

pub fn forget(paths: &Paths, session: &str) {
    let _ = std::fs::remove_dir_all(folder(paths, session));
}

/// Efface les fichiers anciens, envois abandonnés compris, puis les dossiers restés vides.
pub fn sweep(paths: &Paths) {
    let now = SystemTime::now();
    let older = |path: &Path, age: Duration| {
        let changed = std::fs::metadata(path).and_then(|data| data.modified());
        changed.is_ok_and(|at| at < now - age)
    };
    let entries = |path: &Path| {
        let found = std::fs::read_dir(path).into_iter().flatten().flatten();
        found.map(|entry| entry.path()).collect::<Vec<_>>()
    };
    for session in entries(&root(paths)) {
        for folder in entries(&session) {
            let mut emptied = false;
            let files = entries(&folder);
            // Le texte d'un PDF, écrit un peu après lui, part avec lui.
            if files.iter().any(|file| older(file, KEPT)) {
                for file in files {
                    emptied |= std::fs::remove_file(file).is_ok();
                }
            }
            if emptied || older(&folder, SETTLED) {
                let _ = std::fs::remove_dir(folder);
            }
        }
        if older(&session, SETTLED) || entries(&session).is_empty() {
            let _ = std::fs::remove_dir(session);
        }
    }
}

#[cfg(test)]
mod tests;
