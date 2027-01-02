//! Preuve de fin : quand un outil rend la main après avoir modifié du code, ce qui a vraiment tourné
//! après la dernière modification. Lu dans le fil du chat, commun aux outils, jamais dans ce que
//! l'outil affirme. Un « réussi » exige le code 0 du contrôle lui-même, après la dernière
//! modification : au moindre doute, « non confirmé ».

mod output;
pub mod shell;

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant, UNIX_EPOCH};

use merja_protocol::chat::{ChatContent, ChatItem, ChatTool, ToolAction, ToolState};
use merja_protocol::proofs::{Proof, ProofKind, ProofState, Proofs};
use merja_protocol::queue::{AddToQueue, Queue};

use self::shell::Check;
use crate::app::App;
use crate::chat::Position;
use crate::chat::claude::tools::plain;
use crate::error::{ApiError, ApiResult};
use crate::git;
use crate::language::Said;
use crate::present::Tool;

/// Écart toléré entre le départ d'un contrôle et la date d'un fichier.
const TOLERANCE_MS: i64 = 1_500;
const MAX_FILES: usize = 20_000;
/// Pages du fil relues en arrière, au plus.
const MAX_PAGES: usize = 10;
/// Les dates des fichiers ne sont pas relues plus souvent.
const FRESH: Duration = Duration::from_secs(3);
const KEPT: usize = 64;
const MAX_MANIFEST: u64 = 1 << 20;
const KINDS: [ProofKind; 4] =
    [ProofKind::Tests, ProofKind::Types, ProofKind::Lint, ProofKind::Build];

/// Dernier résultat de chaque session, tant que rien n'a changé.
#[derive(Debug, Default)]
pub struct Kept(Mutex<HashMap<String, Entry>>);

#[derive(Debug, Clone)]
struct Entry {
    epoch: String,
    revision: u64,
    at: Instant,
    proofs: Proofs,
}

impl Kept {
    fn lock(&self) -> MutexGuard<'_, HashMap<String, Entry>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// Le dépôt de la session, lu sur le disque.
#[derive(Debug, Clone, Default)]
pub struct Project {
    pub cwd: PathBuf,
    /// Le dépôt modifié, sous chacun des chemins qui y mènent. Un worktree n'est pas toujours celui où
    /// la session a commencé.
    pub roots: Vec<PathBuf>,
    /// L'outil a aussi modifié un autre dépôt.
    pub several: bool,
    pub home: Option<PathBuf>,
    /// Date du fichier de code le plus récent. `None` : inconnue.
    pub code_at_ms: Option<i64>,
    /// Contrôles que le projet sait lancer, une fois par manifeste qui les déclare.
    pub offers: Vec<ProofKind>,
}

/// Documentation, images et journaux ne comptent pas comme du code.
fn code(path: &Path) -> bool {
    // Les réglages que les outils écrivent eux-mêmes dans le dépôt, à chaque autorisation retenue.
    let settings = path.components().any(|part| {
        matches!(part.as_os_str().to_str(), Some(".claude" | ".codex" | ".vibe" | ".gemini"))
    });
    const OTHER: [&str; 19] = [
        "md", "mdx", "txt", "rst", "adoc", "log", "png", "jpg", "jpeg", "gif", "webp", "svg",
        "ico", "avif", "heic", "pdf", "mp4", "mov", "webm",
    ];
    let name = path.file_name().and_then(|name| name.to_str()).unwrap_or_default();
    let other = path.extension().and_then(|end| end.to_str()).map(str::to_ascii_lowercase);
    !settings
        && !other.is_some_and(|end| OTHER.contains(&end.as_str()))
        && !matches!(name, "LICENSE" | "CHANGELOG" | "NOTICE")
}

fn modified_ms(path: &Path) -> Option<i64> {
    let at = std::fs::symlink_metadata(path).ok()?.modified().ok()?;
    i64::try_from(at.duration_since(UNIX_EPOCH).ok()?.as_millis()).ok()
}

/// Date la plus récente des fichiers de code. Un fichier disparu est daté par le dossier qui l'a
/// perdu.
fn latest(top: &Path, files: &[PathBuf]) -> Option<i64> {
    let mut latest = None;
    for file in files.iter().filter(|file| code(file)) {
        let path = top.join(file);
        let at = match std::fs::symlink_metadata(&path) {
            Ok(data) if data.is_dir() => continue,
            Ok(_) => modified_ms(&path),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                path.ancestors().skip(1).find_map(modified_ms)
            }
            Err(_) => return None,
        };
        latest = latest.max(Some(at?));
    }
    latest
}

fn manifest(dir: &Path, name: &str) -> Option<String> {
    let path = dir.join(name);
    let data = std::fs::metadata(&path).ok()?;
    (data.is_file() && data.len() <= MAX_MANIFEST).then(|| std::fs::read_to_string(path).ok())?
}

/// Contrôles que ce dossier déclare.
fn offers(dir: &Path, found: &mut Vec<ProofKind>) {
    if let Some(text) = manifest(dir, "package.json")
        && let Ok(json) = serde_json::from_str::<serde_json::Value>(&text)
    {
        for (name, body) in json["scripts"].as_object().into_iter().flatten() {
            // Le script que `npm init` écrit.
            if body.as_str().is_some_and(|body| body.contains("no test specified")) {
                continue;
            }
            found.extend(match name.as_str() {
                "test" => Some(ProofKind::Tests),
                "typecheck" | "type-check" | "check-types" | "check:types" | "types" | "tsc" => {
                    Some(ProofKind::Types)
                }
                "lint" => Some(ProofKind::Lint),
                "build" => Some(ProofKind::Build),
                _ => None,
            });
        }
    }
    if let Some(text) = manifest(dir, "Cargo.toml") {
        found.extend([ProofKind::Tests, ProofKind::Build]);
        if text.contains("lints") || dir.join("clippy.toml").is_file() {
            found.push(ProofKind::Lint);
        }
    }
    if let Some(text) = manifest(dir, "pyproject.toml") {
        let marks = [
            (ProofKind::Tests, "pytest"),
            (ProofKind::Types, "[tool.mypy"),
            (ProofKind::Types, "[tool.pyright"),
            (ProofKind::Lint, "[tool.ruff"),
        ];
        found.extend(marks.iter().filter(|(_, mark)| text.contains(mark)).map(|(kind, _)| *kind));
    }
    if dir.join("go.mod").is_file() {
        found.extend([ProofKind::Tests, ProofKind::Build]);
    }
}

/// Le dépôt `top`, vu d'une session partie de `cwd`.
pub async fn project(cwd: &Path, top: Option<&Path>, home: Option<&Path>) -> Project {
    let files = match top {
        Some(top) => git::files(top, MAX_FILES).await,
        None => None,
    };
    let (dir, root) = (cwd.to_path_buf(), top.map(Path::to_path_buf));
    let read = tokio::task::spawn_blocking(move || {
        let mut found = Vec::new();
        let mut roots = Vec::new();
        let real = |path: &Path| std::fs::canonicalize(path).ok();
        match &root {
            Some(root) => {
                offers(root, &mut found);
                if *root != dir && dir.starts_with(root) {
                    offers(&dir, &mut found);
                }
                // La session et l'outil ne nomment pas toujours ce dossier par le même chemin.
                let own = git::top(&dir).filter(|own| real(own) == real(root));
                roots.extend(own.map(Path::to_path_buf));
                roots.extend(real(root));
                roots.push(root.clone());
            }
            None => {
                offers(&dir, &mut found);
                roots.extend(real(&dir));
                roots.push(dir);
            }
        }
        let at =
            root.as_deref().zip(files.as_deref()).and_then(|(root, files)| latest(root, files));
        (at, found, roots)
    });
    let (code_at_ms, offers, roots) = read.await.unwrap_or_default();
    let (cwd, home) = (cwd.to_path_buf(), home.map(Path::to_path_buf));
    Project { cwd, roots, several: false, home, code_at_ms, offers }
}

fn touched(tool: &ChatTool) -> impl Iterator<Item = &str> {
    let changed = tool.action == ToolAction::Edit && tool.state == ToolState::Done;
    let files = tool.files.iter().map(|file| file.path.as_str());
    let subject = tool.subject.as_deref().filter(|_| tool.files.is_empty());
    files.chain(subject).filter(move |_| changed)
}

/// Dépôts où l'outil a modifié du code depuis la dernière demande qui l'y a mené, le dernier modifié
/// d'abord.
fn repositories(items: &[ChatItem], cwd: &Path) -> Vec<PathBuf> {
    let mut found: Vec<PathBuf> = Vec::new();
    for item in items.iter().rev() {
        let tool = match &item.content {
            ChatContent::User { .. } if !found.is_empty() => break,
            ChatContent::Tool(tool) => tool,
            _ => continue,
        };
        for path in touched(tool) {
            let path = cwd.join(path);
            let Some(top) = git::top(&path) else { continue };
            if !path.strip_prefix(top).is_ok_and(code) {
                continue;
            }
            let top = std::fs::canonicalize(top).unwrap_or_else(|_| top.to_path_buf());
            if !found.contains(&top) {
                found.push(top);
            }
        }
    }
    found
}

/// La commande d'un appel au shell, quel que soit le nom que l'outil lui donne.
fn command(tool: &ChatTool) -> Option<&str> {
    let shell = matches!(tool.name.as_str(), "Bash" | "shell" | "bash" | "run_shell_command");
    tool.subject.as_deref().filter(|_| shell)
}

impl Project {
    fn holds(&self, path: &Path) -> bool {
        self.roots.iter().any(|root| path.starts_with(root))
    }

    /// Cet appel a-t-il modifié du code du dépôt, par l'outil de modification ?
    fn edited(&self, tool: &ChatTool) -> bool {
        touched(tool).any(|path| {
            let path = self.cwd.join(path);
            let mut roots = self.roots.iter().chain([&self.cwd]);
            roots.find_map(|root| path.strip_prefix(root).ok()).is_some_and(code)
        })
    }

    /// Modification par le shell, que la date des fichiers confirme.
    fn wrote(&self, item: &ChatItem) -> bool {
        let ChatContent::Tool(tool) = &item.content else { return false };
        // Un sous-agent modifie sans que son appel le dise : la date des fichiers tranche aussi.
        (command(tool).is_some_and(shell::edits) || tool.action == ToolAction::Agent)
            && item
                .at_ms
                .zip(self.code_at_ms)
                .is_some_and(|(from, changed)| changed >= from - TOLERANCE_MS)
    }

    fn changes(&self, item: &ChatItem) -> bool {
        matches!(&item.content, ChatContent::Tool(tool) if self.edited(tool)) || self.wrote(item)
    }

    /// Début de ce qui compte : la dernière demande ayant mené à une modification. `None` : aucune
    /// modification, ou sa demande est plus haut dans le fil.
    fn window(&self, items: &[ChatItem]) -> Option<usize> {
        let changed = items.iter().rposition(|item| self.changes(item))?;
        items[..changed].iter().rposition(|item| matches!(item.content, ChatContent::User { .. }))
    }
}

/// Un contrôle lancé, avec son résultat.
#[derive(Debug, Clone)]
struct Run {
    check: Check,
    state: ProofState,
    at_ms: Option<i64>,
    counts: Option<output::Counts>,
}

fn echoed(text: &str, start: &str, end: &str) -> Option<i32> {
    let last = text.lines().rev().find(|line| !line.trim().is_empty())?.trim_end();
    last.strip_prefix(start)?.strip_suffix(end)?.parse().ok()
}

fn announced(text: &str) -> Option<i32> {
    let mut heads = text.lines().filter(|line| line.starts_with("[merja] code "));
    let head = heads.next().filter(|_| heads.next().is_none())?;
    head["[merja] code ".len()..].split(',').next()?.parse().ok()
}

/// Ce que vaut un lancement, sans regarder ce qui a changé depuis. `alone` : seul de son genre dans
/// la ligne, les comptes de la sortie sont les siens.
fn judge(tool: &ChatTool, check: &Check, text: &str, alone: bool) -> ProofState {
    match tool.state {
        ToolState::Running => return ProofState::Running,
        ToolState::Denied | ToolState::Stopped => return ProofState::Unconfirmed,
        ToolState::Done | ToolState::Failed => {}
    }
    // Sans code de l'outil, la commande tourne en arrière-plan ou n'a pas fini : rien de ce qu'elle
    // affiche n'est son résultat.
    let code = tool.exit_code;
    let timed_out = text.contains("Command timed out");
    let lost = text.contains("cd: ")
        && text.lines().any(|line| {
            line.contains("cd: ")
                && (line.contains("No such file") || line.contains("Aucun fichier"))
        });
    let shown = check.echo.as_ref().and_then(|(start, end)| echoed(text, start, end));
    let launched = check.launcher.then(|| announced(text)).flatten();
    let (own, ok, ko) = match (launched, shown) {
        (Some(own), _) => (Some(own), true, true),
        (None, Some(own)) => (Some(own), true, true),
        (None, None) => (code, check.ok, check.ko),
    };
    let own = own.filter(|_| !timed_out);
    // Au-delà de 123 : délai dépassé, programme introuvable ou tué.
    let failed = ko && !lost && own.is_some_and(|own| (1..124).contains(&own));
    let empty = check.kind == ProofKind::Tests && alone && output::nothing_ran(text);
    // `pytest` sort en 5 quand il n'a rien trouvé : ce n'est pas un échec.
    let none_found = empty && check.pytest && own == Some(5);
    if (failed && !none_found) || output::failure(check.kind, text) {
        ProofState::Failed
    } else if ok && code.is_some() && own == Some(0) && !empty && !lost && !check.written_after {
        ProofState::Passed
    } else {
        ProofState::Unconfirmed
    }
}

/// Les contrôles lancés par les commandes de ces éléments, chacun jugé contre les modifications.
fn runs(items: &[ChatItem], project: &Project) -> Vec<Run> {
    let last_edit = items.iter().rposition(|item| project.changes(item));
    let mut all = Vec::new();
    for (at, item) in items.iter().enumerate() {
        let ChatContent::Tool(tool) = &item.content else { continue };
        let Some(line) = command(tool) else { continue };
        let cwd = tool.cwd.as_deref().map(|cwd| cwd.strip_prefix("file://").unwrap_or(cwd));
        let cwd = cwd.map_or_else(|| project.cwd.clone(), |cwd| project.cwd.join(cwd));
        let checks = shell::checks(line, Some(&cwd), project.home.as_deref());
        let text = plain(tool.output.as_deref().unwrap_or_default());
        for check in &checks {
            let placed = check.dir.as_deref().filter(|dir| dir.is_absolute());
            // Un contrôle d'un autre dépôt ne dit rien de celui-ci.
            if placed.is_some_and(|dir| !project.holds(dir)) {
                continue;
            }
            let alone = checks.iter().filter(|other| other.kind == check.kind).count() == 1;
            let mut state = judge(tool, check, &text, alone);
            let counted = check.kind == ProofKind::Tests && alone && !tool.output_truncated;
            let counts = counted.then(|| output::counts(&text)).flatten();
            let edited_since = last_edit.is_some_and(|edit| edit > at);
            let changed_since = item
                .at_ms
                .zip(project.code_at_ms)
                .is_some_and(|(from, changed)| changed > from + TOLERANCE_MS);
            if state != ProofState::Running {
                if edited_since || changed_since {
                    state = ProofState::Stale;
                } else if state == ProofState::Passed
                    && (placed.is_none() || item.at_ms.is_none() || project.code_at_ms.is_none())
                {
                    state = ProofState::Unconfirmed;
                }
            }
            all.push(Run { check: check.clone(), state, at_ms: item.at_ms, counts });
        }
    }
    all
}

/// Quelque chose a pu lancer un contrôle depuis la dernière modification, sans qu'on sache lequel : un
/// script au nom parlant, qui est rendu, ou un sous-agent, dont le travail n'est pas dans ce fil.
fn unknown(items: &[ChatItem], project: &Project) -> Option<Option<String>> {
    let last_edit = items
        .iter()
        .rposition(|item| matches!(&item.content, ChatContent::Tool(tool) if project.edited(tool)));
    let after = &items[last_edit.map_or(0, |at| at + 1)..];
    after.iter().rev().find_map(|item| {
        let ChatContent::Tool(tool) = &item.content else { return None };
        if tool.state == ToolState::Denied {
            return None;
        }
        match command(tool) {
            Some(line) => shell::suspect(line).map(Some),
            None => (tool.action == ToolAction::Agent).then_some(None),
        }
    })
}

/// Les contrôles d'avant la demande qui a modifié le code : tous dépassés.
fn earlier(items: &[ChatItem], project: &Project) -> Vec<Run> {
    let denied = |item: &ChatItem| matches!(&item.content, ChatContent::Tool(tool) if tool.state == ToolState::Denied);
    let ran: Vec<ChatItem> = items.iter().filter(|item| !denied(item)).cloned().collect();
    runs(&ran, project)
}

/// Le dossier et le lanceur d'un contrôle, et sa commande s'il n'en couvre qu'une partie.
type Scope<'a> = (Option<&'a Path>, &'a str, &'a str);

fn rank(state: ProofState) -> u8 {
    match state {
        ProofState::Failed => 0,
        ProofState::Running => 1,
        ProofState::Unconfirmed => 2,
        ProofState::Stale => 3,
        ProofState::Passed | ProofState::NotRun => 4,
    }
}

/// Ce qu'il faut montrer d'un genre de contrôle. Chaque dossier, chaque lanceur et chaque partie
/// garde son dernier résultat : un paquet qui réussit n'efface pas l'échec d'un autre, ni `npm test`
/// celui de `cargo test`. Seul le contrôle entier remplace ce qui le précède.
fn pick(runs: &[&Run]) -> Option<Proof> {
    let mut standing: BTreeMap<Scope, (usize, &Run)> = BTreeMap::new();
    for (order, run) in runs.iter().enumerate() {
        let (dir, runner) = (run.check.dir.as_deref(), run.check.runner.as_str());
        let whole = !run.check.partial;
        if whole && run.state != ProofState::Running {
            standing.retain(|(known, by, _), _| (*known, *by) != (dir, runner));
        }
        let part = if whole { "" } else { run.check.label.as_str() };
        standing.insert((dir, runner, part), (order, run));
    }
    // Un résultat dépassé s'efface devant un plus frais du même lanceur, dans son dossier ou au-dessus.
    let fresh: Vec<(Option<&Path>, &str)> = standing
        .iter()
        .filter(|(_, (_, run))| run.state != ProofState::Stale)
        .map(|((dir, runner, _), _)| (*dir, *runner))
        .collect();
    let covered = |dir: Option<&Path>, runner: &str| {
        fresh.iter().any(|(over, by)| {
            *by == runner
                && match (dir, over) {
                    (Some(dir), Some(over)) => dir.starts_with(over),
                    (dir, over) => dir == *over,
                }
        })
    };
    let kept: Vec<(Scope, (usize, &Run))> = standing
        .iter()
        .filter(|((dir, runner, _), (_, run))| {
            run.state != ProofState::Stale || !covered(*dir, runner)
        })
        .map(|(key, value)| (*key, *value))
        .collect();
    let (_, (_, run)) = kept.iter().min_by_key(|(_, (order, run))| {
        (rank(run.state), run.check.partial, std::cmp::Reverse(*order))
    })?;
    // Réussi en partie seulement si un lanceur n'a pas eu son contrôle entier.
    let whole = |dir: Option<&Path>, runner: &str| {
        kept.iter().any(|((d, by, part), _)| (*d, *by) == (dir, runner) && part.is_empty())
    };
    let partial = if run.state == ProofState::Passed {
        kept.iter().any(|((dir, runner, _), _)| !whole(*dir, runner))
    } else {
        run.check.partial
    };
    Some(Proof {
        kind: run.check.kind,
        state: run.state,
        label: Some(run.check.label.clone()),
        at_ms: run.at_ms,
        passed: run.counts.map(|c| c.passed),
        failed: run.counts.map(|c| c.failed),
        skipped: run.counts.map(|c| c.skipped),
        partial,
    })
}

/// La preuve, d'après la fin du fil et le dépôt.
#[must_use]
pub fn assemble(items: &[ChatItem], project: &Project) -> Proofs {
    let (before, items) = items.split_at(project.window(items).unwrap_or(0));
    if !items.iter().any(|item| project.changes(item)) {
        return Proofs::default();
    }
    let edits = items
        .iter()
        .filter(|item| matches!(&item.content, ChatContent::Tool(tool) if project.edited(tool)));
    let changed_at_ms = edits.filter_map(|item| item.at_ms).max().max(project.code_at_ms);
    let runs = runs(items, project);
    let unknown = unknown(items, project);
    let earlier = earlier(before, project);
    let proof = |kind: ProofKind| {
        let of_kind: Vec<&Run> = runs.iter().filter(|run| run.check.kind == kind).collect();
        // Deux manifestes le déclarent et un seul lanceur a tourné : l'autre moitié n'est pas prouvée.
        let declared = project.offers.iter().filter(|offered| **offered == kind).count();
        let runners: BTreeSet<&str> = of_kind.iter().map(|run| run.check.runner.as_str()).collect();
        let picked = pick(&of_kind).map(|mut proof| {
            let missing = project.several || runners.len() < declared;
            proof.partial |= proof.state == ProofState::Passed && missing;
            proof
        });
        picked.or_else(|| {
            let old = earlier.iter().rfind(|run| run.check.kind == kind);
            let (state, label, at_ms) = match (&unknown, old) {
                (Some(label), _) => (ProofState::Unconfirmed, label.clone(), None),
                (None, Some(run)) => (ProofState::Stale, Some(run.check.label.clone()), run.at_ms),
                (None, None) => (ProofState::NotRun, None, None),
            };
            project.offers.contains(&kind).then_some(Proof {
                kind,
                state,
                label,
                at_ms,
                passed: None,
                failed: None,
                skipped: None,
                partial: false,
            })
        })
    };
    Proofs { changed_at_ms, items: KINDS.into_iter().filter_map(proof).collect() }
}

pub async fn read(app: &App, id: &str) -> ApiResult<Proofs> {
    let session = app.sessions.get(id)?;
    let tool = app.sessions.watched(id).and_then(|info| info.tool);
    if !tool.is_some_and(Tool::has_journal) {
        return Ok(Proofs::default());
    }
    let chat = app.chats.read(id, &Position::default()).await?;
    // Rien tant que l'outil travaille ou attend une réponse.
    if chat.busy || !chat.requests.is_empty() {
        return Ok(Proofs::default());
    }
    let same = |one: &&Entry| {
        one.epoch == chat.epoch && one.revision == chat.revision && one.at.elapsed() < FRESH
    };
    if let Some(known) = app.proofs.lock().get(id).filter(same) {
        return Ok(known.proofs.clone());
    }
    let cwd = Path::new(&session.cwd);
    let (mut items, mut earlier) = (chat.items, chat.has_earlier);
    let mut repos = repositories(&items, cwd);
    let home = Some(app.paths.home.as_path());
    let mut project = {
        let top = repos.first().map(PathBuf::as_path).or_else(|| git::top(cwd));
        project(cwd, top, home).await
    };
    for _ in 0..MAX_PAGES {
        let Some(first) = items.first().filter(|_| earlier).map(|item| item.order) else { break };
        if project.window(&items).is_some() {
            break;
        }
        let at = Position { epoch: Some(chat.epoch.clone()), since: None, before: Some(first) };
        let page = app.chats.read(id, &at).await?;
        earlier = page.has_earlier;
        items.splice(0..0, page.items);
        let known = repos.first().cloned();
        repos = repositories(&items, cwd);
        if let Some(top) = repos.first().filter(|top| Some(*top) != known.as_ref()) {
            project = self::project(cwd, Some(top), home).await;
        }
    }
    project.several = repos.len() > 1;
    let proofs = assemble(&items, &project);
    let mut kept = app.proofs.lock();
    if kept.len() >= KEPT {
        kept.clear();
    }
    let entry = Entry {
        epoch: chat.epoch,
        revision: chat.revision,
        at: Instant::now(),
        proofs: proofs.clone(),
    };
    kept.insert(id.to_owned(), entry);
    Ok(proofs)
}

/// `{}` : les contrôles voulus.
const RUN: Said = Said {
    fr: "Merja : lance ces contrôles, au premier plan et chacun seul (sans `| tail` ni `|| true`), \
         sans rien modifier d'autre, puis donne leurs résultats : {}.",
    en: "Merja: run these checks, in the foreground and one at a time (without `| tail` or `|| true`), \
         change nothing else, then give their results: {}.",
};

/// La même demande, déjà en file dans une langue ou dans une autre.
fn same_request(waiting: &str, wanted: &str) -> bool {
    let names = |text: &str| {
        RUN.all().into_iter().find_map(|sentence| {
            let (start, end) = sentence.split_once("{}")?;
            text.strip_prefix(start)?.strip_suffix(end).map(str::to_owned)
        })
    };
    names(waiting).is_some_and(|found| Some(found) == names(wanted))
}

/// La demande écrite à l'outil. `None` : rien à relancer.
#[must_use]
pub fn request(proofs: &Proofs) -> Option<String> {
    let wanted = proofs.items.iter().filter(|proof| {
        matches!(proof.state, ProofState::NotRun | ProofState::Stale | ProofState::Unconfirmed)
    });
    let names: Vec<String> = wanted
        .map(|proof| {
            let name = match proof.kind {
                ProofKind::Tests => "tests",
                ProofKind::Types => "types",
                ProofKind::Lint => "lint",
                ProofKind::Build => "build",
            };
            // Un script qu'on ne connaît pas ne prouvera rien de plus la fois suivante.
            let known = |label: &&String| {
                shell::checks(label, None, None).iter().any(|check| check.kind == proof.kind)
            };
            match proof.label.as_ref().filter(known) {
                Some(label) => format!("{name} (`{label}`)"),
                None => name.to_owned(),
            }
        })
        .collect();
    (!names.is_empty()).then(|| RUN.now().replace("{}", &names.join(", ")))
}

/// Met la demande en file. Merja n'exécute rien lui-même.
pub async fn ask(app: &App, id: &str) -> ApiResult<Queue> {
    app.sessions.get(id)?;
    let tool = app.sessions.watched(id).and_then(|info| info.tool);
    if !tool.is_some_and(Tool::has_journal) {
        return Err(ApiError::not_found("chat_unavailable", "this session has no conversation"));
    }
    let text = request(&read(app, id).await?)
        .ok_or_else(|| ApiError::conflict("nothing_to_run", "no check needs to be run"))?;
    let queue = app.queue.read(id);
    if queue.items.iter().any(|item| same_request(&item.text, &text)) {
        return Ok(queue);
    }
    let message = AddToQueue { text, images: Vec::new(), files: Vec::new(), resume: false };
    app.queue.add(app, id, message)
}

#[cfg(test)]
mod tests;
