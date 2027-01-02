//! Captures allégées : une capture d'écran lue par l'IA est réduite à la taille utile, et un écran
//! déjà vu n'est pas renvoyé. Tout se passe dans le processus court appelé par l'outil : aucune image
//! n'est gardée, seulement l'empreinte de celles qui ont été lues.
//!
//! Relire le même fichier rend toujours un cran de plus : l'image, puis sa pleine taille.

mod seen;
#[cfg(test)]
mod tests;

use std::io::Cursor;
use std::path::{Path, PathBuf};

use base64::Engine;
use base64::engine::general_purpose::STANDARD;
use image::codecs::png::{CompressionType, FilterType, PngEncoder};
use image::imageops::FilterType as Resampling;
use image::{DynamicImage, ImageReader, Limits};
use serde_json::{Value, json};

use self::seen::{Choice, Seen};
use crate::config::Settings;
use crate::language::Said;
use crate::paths::Paths;
use crate::say;
use crate::util::{now_ms, read_json, sha256_hex, to_ms};

/// Lecture d'une capture, proposée à un outil par le serveur MCP de Merja.
pub const TOOL: &str = "view_capture";
/// Pour Codex, qui ne montre au modèle que le début des consignes, pas la description des outils.
pub const GUIDE: Said = Said {
    fr: "Capture d'écran : view_capture, pas view_image. ",
    en: "Screenshot: view_capture, not view_image. ",
};
const REDUCED: Said = Said { fr: "Capture réduite par Merja", en: "Screenshot shrunk by Merja" };
const MAX_BYTES: u64 = 40 * 1024 * 1024;
const MAX_PIXELS: u64 = 40_000_000;
/// En dessous, une icône ou une vignette : il n'y a rien à gagner.
const MIN_PIXELS: u64 = 200_000;
/// Un gain plus faible ne vaut pas une image moins nette.
const WORTH: f64 = 0.85;

/// Jusqu'où réduire sans perdre un défaut. **Mesuré** sur des écrans d'essai aux défauts connus.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Sizes {
    /// Part de la largeur d'un écran d'ordinateur ou de tablette.
    screen: f64,
    /// Largeur d'une capture de téléphone, prise deux ou trois fois plus grande que l'écran.
    phone: u32,
}

/// 768 pour un écran de 1280, 468 pour un téléphone : autant de défauts trouvés qu'en pleine taille,
/// par Opus et par Sonnet. Haiku en perd plus de la moitié.
pub const CLAUDE: Sizes = Sizes { screen: 0.6, phone: 468 };
/// Moins à l'aise : des défauts manquent à 585 pour un téléphone. Un écran d'ordinateur reste entier :
/// à 1024 le gain est mince, et Codex redemande la pleine taille.
pub const CODEX: Sizes = Sizes { screen: 1.0, phone: 780 };

impl Sizes {
    /// D'après le modèle qui lit. `None` pour ceux qui perdent des défauts, et ceux jamais mesurés.
    #[must_use]
    pub fn for_model(model: &str) -> Option<Self> {
        let is = |families: &[&str]| families.iter().any(|family| model.contains(family));
        if is(&["opus", "sonnet"]) {
            return Some(CLAUDE);
        }
        is(&["astra", "luna"]).then_some(CODEX)
    }

    /// `None` : l'image reste telle quelle. Une page entière, très haute, n'a pas été mesurée.
    fn of(self, (width, height): (u32, u32)) -> Option<(u32, u32)> {
        let shape = f64::from(height) / f64::from(width);
        let wanted = if shape <= 1.6 {
            (f64::from(width) * self.screen).round()
        } else if shape <= 2.4 && width <= 1400 {
            f64::from(self.phone)
        } else {
            return None;
        };
        let ratio = wanted / f64::from(width);
        #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
        let size = (wanted as u32, (f64::from(height) * ratio).round() as u32);
        (ratio <= WORTH).then_some(size)
    }
}

/// Une capture lue par l'IA.
pub struct Look<'a> {
    /// La conversation qui la lit : un sous-agent ne voit pas ce qu'a lu celui qui l'a lancé.
    pub reader: &'a str,
    pub path: &'a Path,
    pub bytes: &'a [u8],
    /// `None` : l'outil juge mal une image réduite.
    pub sizes: Option<Sizes>,
}

#[derive(Debug, PartialEq)]
pub enum Answer {
    /// Au pixel près, une capture déjà lue : la phrase qui le dit.
    Same(String),
    Smaller {
        png: Vec<u8>,
        size: (u32, u32),
        note: String,
    },
}

/// `None` : l'IA voit l'original, au moindre doute aussi.
pub fn look(paths: &Paths, session: &str, look: &Look<'_>) -> Option<Answer> {
    if look.bytes.len() as u64 > MAX_BYTES || !enabled(paths) || joined(paths, look.path) {
        return None;
    }
    let image = decode(look.bytes)?;
    let from = (image.width(), image.height());
    if u64::from(from.0) * u64::from(from.1) < MIN_PIXELS {
        return None;
    }
    let to = look.sizes.and_then(|sizes| sizes.of(from));
    let pixels = image.to_rgba8();
    let this = Seen {
        path: look.path.to_path_buf(),
        changed_at_ms: modified(look.path),
        print: format!("{}x{} {}", from.0, from.1, sha256_hex(pixels.as_raw())),
        at_ms: now_ms(),
        choice: Choice::Whole,
    };
    match seen::record(paths, session, look.reader, this, to.is_some())? {
        (Choice::Whole, _) => None,
        (Choice::Same, first) => {
            let first = first?;
            Some(Answer::Same(say!(
                fr: "Rien n'a changé : cette capture est identique, au pixel près, à {}, que tu as lue \
                     {}. Inutile de la relire, sauf si tu as perdu la première de vue.",
                en: "Nothing changed: this screenshot is identical, pixel for pixel, to {}, which you read \
                     {}. No need to read it again, unless you have lost sight of the first one.",
                first.path.display(),
                clock(first.at_ms)
            )))
        }
        (Choice::Smaller, _) => {
            let to = to?;
            let png = shrink(&image, to)?;
            let note = say!(
                fr: "{}, de {}x{} à {}x{}. Réponds avec cette image. La pleine taille coûte trois \
                     fois plus : relis le fichier seulement si un texte reste illisible.",
                en: "{}, from {}x{} to {}x{}. Answer with this image. Full size costs three times \
                     more: read the file again only if some text is still unreadable.",
                REDUCED.now(), from.0, from.1, to.0, to.1
            );
            Some(Answer::Smaller { png, size: to, note })
        }
    }
}

/// Le réglage est lu dans le fichier : ce processus n'est pas l'agent.
fn enabled(paths: &Paths) -> bool {
    let read = read_json::<Settings>(&paths.config().join("config.json"));
    read.ok().is_some_and(|settings| settings.unwrap_or_default().light_captures)
}

/// Les images de l'utilisateur, déjà réduites par les apps.
fn joined(paths: &Paths, path: &Path) -> bool {
    let state = paths.state();
    ["images", "files"].iter().any(|folder| path.starts_with(state.join(folder)))
}

fn modified(path: &Path) -> Option<i64> {
    std::fs::metadata(path).and_then(|data| data.modified()).ok().map(to_ms)
}

fn decode(bytes: &[u8]) -> Option<DynamicImage> {
    let open = || ImageReader::new(Cursor::new(bytes)).with_guessed_format().ok();
    let (width, height) = open()?.into_dimensions().ok()?;
    if u64::from(width) * u64::from(height) > MAX_PIXELS {
        return None;
    }
    let mut reader = open()?;
    let mut limits = Limits::default();
    limits.max_alloc = Some(MAX_PIXELS * 8);
    reader.limits(limits);
    reader.decode().ok()
}

fn shrink(image: &DynamicImage, (width, height): (u32, u32)) -> Option<Vec<u8>> {
    let small = image.resize_exact(width, height, Resampling::Lanczos3);
    // Sans transparence, une capture pèse un quart de moins.
    let small = if image.color().has_alpha() { small } else { DynamicImage::from(small.to_rgb8()) };
    let mut png = Vec::new();
    let encoder =
        PngEncoder::new_with_quality(&mut png, CompressionType::Default, FilterType::Adaptive);
    small.write_with_encoder(encoder).ok()?;
    Some(png)
}

fn clock(at_ms: i64) -> String {
    let at = jiff::Timestamp::from_millisecond(at_ms).unwrap_or_default();
    let format = Said { fr: "à %-H h %M", en: "at %-H:%M" };
    at.to_zoned_datetime(jiff::tz::TimeZone::system()).strftime(format.now()).to_string()
}

/// Ce que Claude Code reçoit après une lecture (`PostToolUse`). Ses autorisations ont déjà décidé :
/// seul le contenu change, jamais l'accord.
pub fn after_read(paths: &Paths, session: &str, input: &Value) -> Option<Value> {
    let answer = &input["tool_response"];
    if input["tool_name"] != "Read" || answer["type"] != "image" {
        return None;
    }
    let path = PathBuf::from(input["tool_input"]["file_path"].as_str()?);
    let bytes = STANDARD.decode(answer["file"]["base64"].as_str()?).ok()?;
    let reader = input["agent_id"].as_str().unwrap_or_default();
    // Le modèle d'un sous-agent, quand c'est lui qui lit.
    let sizes = input["model"].as_str().and_then(Sizes::for_model);
    let asked = Look { reader, path: &path, bytes: &bytes, sizes };
    let mut said = json!({ "hookEventName": "PostToolUse" });
    said["updatedToolOutput"] = match look(paths, session, &asked)? {
        Answer::Same(text) => json!({ "type": "text", "file": {
            "filePath": path, "content": text, "numLines": 1, "startLine": 1, "totalLines": 1,
        } }),
        Answer::Smaller { png, size: (width, height), note } => {
            said["additionalContext"] = json!(note);
            let mut smaller = answer.clone();
            smaller["file"]["base64"] = json!(STANDARD.encode(png));
            smaller["file"]["type"] = json!("image/png");
            smaller["file"]["dimensions"]["displayWidth"] = json!(width);
            smaller["file"]["dimensions"]["displayHeight"] = json!(height);
            smaller
        }
    };
    Some(json!({ "hookSpecificOutput": said }))
}

/// Ce que la conversation montre d'une capture réduite, d'après la note que Claude Code a gardée.
#[must_use]
pub fn noted(note: &str) -> Option<String> {
    REDUCED
        .all()
        .iter()
        .any(|start| note.starts_with(start))
        .then(|| note.split_inclusive(". ").next().unwrap_or(note).trim().to_owned())
}

/// Claude Code vient de résumer ou de vider la conversation : ce qu'elle avait vu n'y est plus.
pub fn started(paths: &Paths, session: &str, input: &Value) {
    if input["source"] == "compact" || input["source"] == "clear" {
        forget(paths, session);
    }
}

/// Description pour le serveur MCP. Courte : elle pèse au départ de chaque session.
pub fn tool() -> Value {
    json!({
        "name": TOOL,
        "description": Said { fr: "Voir une capture d'écran avec moins de tokens que view_image, ou apprendre \
                        que l'écran n'a pas changé.", en: "See a screenshot with fewer tokens than view_image, or learn that the screen has not changed." }.now(),
        "inputSchema": {
            "type": "object",
            "properties": { "path": { "type": "string", "description": Said { fr: "Chemin absolu", en: "Absolute path" }.now() } },
            "required": ["path"],
        },
        "annotations": { "readOnlyHint": true, "openWorldHint": false },
    })
}

/// Contenu rendu à l'outil. Le fichier est lu ici, et seulement s'il est une image.
pub fn call(paths: &Paths, session: &str, params: &Value) -> Result<Vec<Value>, String> {
    let path = PathBuf::from(params["arguments"]["path"].as_str().unwrap_or_default());
    if !path.is_absolute() {
        return Err(Said {
            fr: "Donne le chemin absolu de l'image.",
            en: "Give the absolute path of the image.",
        }
        .now()
        .to_owned());
    }
    let size = std::fs::metadata(&path).ok().filter(std::fs::Metadata::is_file);
    let size = size
        .ok_or(Said { fr: "Ce fichier n'existe pas.", en: "This file does not exist." }.now())?
        .len();
    if size > MAX_BYTES {
        return Err(Said {
            fr: "Cette image est trop lourde : ouvre-la avec ton outil habituel.",
            en: "This image is too large: open it with your usual tool.",
        }
        .now()
        .to_owned());
    }
    let bytes = std::fs::read(&path).map_err(|_| {
        Said { fr: "Ce fichier ne se lit pas.", en: "This file cannot be read." }.now()
    })?;
    let kind = image::guess_format(&bytes).ok().filter(|kind| kind.reading_enabled());
    let kind = kind.ok_or(
        Said {
            fr: "Ce fichier n'est ni un PNG, ni un JPEG, ni un WebP.",
            en: "This file is not a PNG, JPEG or WebP.",
        }
        .now(),
    )?;
    let text = |text: String| json!({ "type": "text", "text": text });
    let shown = |data: &[u8], kind: &str| json!({ "type": "image", "data": STANDARD.encode(data), "mimeType": kind });
    // Codex dit quel modèle appelle, et de quelle conversation.
    let turn = &params["_meta"]["x-codex-turn-metadata"];
    let reader = turn["thread_id"].as_str().unwrap_or_default();
    let sizes = turn["model"].as_str().and_then(Sizes::for_model);
    let asked = Look { reader, path: &path, bytes: &bytes, sizes };
    Ok(match look(paths, session, &asked) {
        None => vec![shown(&bytes, kind.to_mime_type())],
        Some(Answer::Same(note)) => vec![text(note)],
        Some(Answer::Smaller { png, note, .. }) => vec![shown(&png, "image/png"), text(note)],
    })
}

pub use seen::{forget, sweep};
