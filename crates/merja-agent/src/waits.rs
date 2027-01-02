//! Attentes : une session dit ce qu'elle attend et finit son tour ; Merja surveille, puis lui écrit.
//!
//! Une attente prévient au plus une fois : elle est retirée du disque avant que l'avis parte. Aucune
//! n'exécute quoi que ce soit.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError, Weak};
use std::time::Duration;

use merja_protocol::pulls::{CheckState, PullState};
use merja_protocol::sessions::{Session, SessionState};
use merja_protocol::system::Topic;
use merja_protocol::waits::{AddWait, Wait, WaitAnswer, WaitEvent, Waits as List};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use tokio::net::TcpStream;
use tokio::task::JoinHandle;

use crate::app::App;
use crate::dropbox;
use crate::error::{ApiError, ApiResult};
use crate::events::Events;
use crate::github::{self, PullChecks};
use crate::language::Said;
use crate::paths::Paths;
use crate::present::Tool;
use crate::say;
use crate::sessions::Sessions;
use crate::shortcmd;
use crate::team;
use crate::util::{create_private_dir, now_ms, random_hex, read_json, write_json};

/// Demandes de la commande `merja`, par la socket locale.
pub const ROUTE: &str = "/admin/wait";
const TICK: Duration = Duration::from_millis(500);
pub const MAX_PER_SESSION: usize = 10;
const DEFAULT_MINUTES: u32 = 60;
const MAX_MINUTES: u32 = 12 * 60;
const MINUTE_MS: i64 = 60_000;
const PORT_EVERY_MS: i64 = 5_000;
/// Les contrôles d'une PR sont lus souvent au début, puis deux fois moins.
const CHECKS_EVERY_MS: i64 = 30_000;
const CHECKS_SLOWER_MS: i64 = 60_000;
const CHECKS_SLOWER_AFTER_MS: i64 = 10 * MINUTE_MS;
const REFUSED_MS: i64 = 30_000;
const NOTE_LIMIT: usize = 100;
const LABEL_LIMIT: usize = 60;
const FAILED_NAMED: usize = 5;
const RESUME: Said = Said { fr: "Reprends où tu en étais.", en: "Pick up where you left off." };

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
enum What {
    Checks { project: PathBuf, repository: String, number: u32 },
    Port { port: u16 },
    Session { session: String },
    Command { run: String },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
struct Stored {
    session: String,
    what: What,
    wait: Wait,
}

/// Ce que demande la commande `merja`, par la socket ou par le dépôt. La session n'en fait pas
/// partie : la socket la donne à part, le dépôt la tient de son dossier.
#[derive(Debug, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
pub enum Order {
    Wait {
        event: WaitEvent,
        target: String,
        #[serde(default)]
        minutes: Option<u32>,
    },
    Cancel {
        id: String,
    },
    /// Une demande sans rapport avec la conversation, voir `topic`.
    Topic {
        title: String,
        request: String,
    },
}

#[derive(Debug, Serialize, Deserialize)]
pub struct WaitCall {
    pub session: String,
    pub order: Order,
}

/// Réponse à la commande, en clair pour l'outil.
#[derive(Debug, Serialize, Deserialize)]
pub struct Reply {
    pub ok: bool,
    pub text: String,
}

#[derive(Debug)]
pub struct Waits {
    paths: Paths,
    events: Events,
    list: Mutex<Vec<Stored>>,
}

fn file(paths: &Paths) -> PathBuf {
    paths.state().join("waits.json")
}

fn unknown_wait() -> ApiError {
    ApiError::not_found("wait_not_found", "this wait is already over")
}

fn target_invalid(message: &str) -> ApiError {
    ApiError::invalid("invalid_wait", message)
}

/// Texte venu d'ailleurs, mis entre guillemets dans un message : ni caractère invisible, ni
/// guillemet qui le refermerait, et borné.
pub(crate) fn clean(text: &str, limit: usize) -> String {
    let hidden = |c: char| matches!(c, '\u{200b}'..='\u{200f}' | '\u{2028}'..='\u{202e}' | '\u{2066}'..='\u{2069}' | '\u{feff}');
    let text: String = text
        .chars()
        .filter(|c| !hidden(*c))
        .map(|c| if c.is_control() { ' ' } else { c })
        .map(|c| if matches!(c, '«' | '»' | '“' | '”') { '"' } else { c })
        .collect();
    let words = text.split_whitespace().collect::<Vec<_>>().join(" ");
    words.chars().take(limit).collect()
}

/// Résultat des contrôles. `None` : il en reste à attendre.
fn verdict(checks: &PullChecks) -> Option<String> {
    let number = checks.number;
    match checks.state {
        PullState::Merged => {
            return Some(say!(fr: "la PR {number} est fusionnée", en: "PR {number} is merged"));
        }
        PullState::Closed => {
            return Some(
                say!(fr: "la PR {number} est fermée sans fusion", en: "PR {number} was closed without merging"),
            );
        }
        PullState::Open => {}
    }
    let running = checks.unfinished
        || checks.overall == Some(CheckState::Running)
        || checks.list.iter().any(|check| check.state == CheckState::Running);
    if running || checks.list.is_empty() {
        return None;
    }
    let failed: Vec<String> = checks
        .list
        .iter()
        .filter(|check| check.state == CheckState::Failed)
        .map(|check| say!(fr: "« {} »", en: "“{}”", clean(&check.name, LABEL_LIMIT)))
        .collect();
    let start =
        say!(fr: "contrôles de la PR {number} terminés", en: "checks for PR {number} finished");
    Some(match failed.len() {
        // La liste est bornée : l'état d'ensemble peut en savoir plus.
        0 if checks.overall == Some(CheckState::Failed) => {
            say!(fr: "{start}, avec des échecs", en: "{start}, with failures")
        }
        0 => say!(fr: "{start}, sans échec", en: "{start}, none failed"),
        count => {
            let named = failed.iter().take(FAILED_NAMED).cloned().collect::<Vec<_>>().join(", ");
            say!(fr: "{start}, {count} en échec : {named}", en: "{start}, {count} failed: {named}")
        }
    })
}

fn checks_interval(age_ms: i64) -> i64 {
    if age_ms < CHECKS_SLOWER_AFTER_MS { CHECKS_EVERY_MS } else { CHECKS_SLOWER_MS }
}

fn expired(stored: &Stored) -> String {
    let target = &stored.wait.target;
    let what = match stored.what {
        What::Checks { .. } => {
            say!(fr: "les contrôles de la PR {target} ne sont pas terminés", en: "checks for PR {target} are not finished")
        }
        What::Port { .. } => {
            say!(fr: "le port {target} ne répond toujours pas", en: "port {target} still does not answer")
        }
        What::Session { .. } => {
            say!(fr: "« {target} » n'a pas fini", en: "“{target}” has not finished")
        }
        What::Command { .. } => {
            say!(fr: "la commande « {target} » n'a pas fini", en: "command “{target}” has not finished")
        }
    };
    say!(fr: "délai dépassé, {what}", en: "time limit reached, {what}")
}

fn notice(stored: &Stored, result: &str) -> String {
    let note = stored
        .wait
        .note
        .as_ref()
        .map(|note| say!(fr: " (note : « {note} »)", en: " (note: “{note}”)"));
    format!("{result}{}. {}", note.unwrap_or_default(), RESUME.now())
}

async fn answers(port: u16) -> bool {
    let connecting = TcpStream::connect(("127.0.0.1", port));
    matches!(tokio::time::timeout(TICK, connecting).await, Ok(Ok(_)))
}

/// Ce qu'une session est devenue. `None` : elle a encore à faire.
fn finished(target: Option<&Session>, name: &str) -> Option<(String, i64)> {
    let Some(session) = target else {
        return Some((say!(fr: "« {name} » a été fermée", en: "“{name}” was closed"), 0));
    };
    if session.state == SessionState::Interrupted {
        return Some((say!(fr: "« {name} » est interrompue", en: "“{name}” is interrupted"), 0));
    }
    let rest = team::rest(session, session.tool_left)?;
    let rest = if session.tool_left { 0 } else { rest };
    Some((say!(fr: "« {name} » a fini", en: "“{name}” has finished"), rest))
}

/// Dossiers où un lancement de `via-merja` a pu écrire.
fn run_folders(app: &App, session: &str) -> Vec<PathBuf> {
    let own = shortcmd::runs(&app.paths, session);
    let dropped = app.sessions.drop_folder(session).map(|folder| folder.join("runs"));
    std::iter::once(own).chain(dropped).collect()
}

fn run_file(folders: &[PathBuf], run: &str, kind: &str) -> Option<(PathBuf, Vec<u8>)> {
    let name = format!("{run}.{kind}");
    folders.iter().find_map(|folder| {
        let content = dropbox::read_at(&dropbox::open(folder).ok()?, &name)?;
        Some((folder.clone(), content))
    })
}

/// Fin d'un lancement, d'après son fichier d'état.
fn ended(folders: &[PathBuf], run: &str, label: &str) -> Option<String> {
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct End {
        code: i32,
        seconds: u64,
    }
    let (folder, content) = run_file(folders, run, "end")?;
    let End { code, seconds } = serde_json::from_slice(&content).ok()?;
    let log = folder.join(format!("{run}.log"));
    Some(say!(
        fr: "la commande « {label} » est terminée (code {code}, {seconds} s), journal : {}",
        en: "command “{label}” is done (code {code}, {seconds} s), log: {}",
        log.display()
    ))
}

impl Waits {
    pub fn load(paths: &Paths, events: Events) -> std::io::Result<Self> {
        let list = read_json(&file(paths))?.unwrap_or_default();
        Ok(Self { paths: paths.clone(), events, list: Mutex::new(list) })
    }

    fn lock(&self) -> MutexGuard<'_, Vec<Stored>> {
        self.list.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn save(&self, list: &[Stored]) -> std::io::Result<()> {
        create_private_dir(&self.paths.state())?;
        write_json(&file(&self.paths), &list)
    }

    fn count(&self, session: &str) -> usize {
        self.lock().iter().filter(|one| one.session == session).count()
    }

    fn announce(&self, sessions: &Sessions, session: &str) {
        sessions.set_waits(session, u32::try_from(self.count(session)).unwrap_or(u32::MAX));
        self.events.changed(Topic::Chat, Some(session.to_owned()));
    }

    /// Au démarrage de l'agent.
    pub fn announce_all(&self, sessions: &Sessions) {
        let waiting: HashSet<String> = self.lock().iter().map(|one| one.session.clone()).collect();
        for session in waiting {
            self.announce(sessions, &session);
        }
    }

    #[must_use]
    pub fn read(&self, session: &str) -> List {
        let list = self.lock();
        let own = list.iter().filter(|one| one.session == session);
        List { items: own.map(|one| one.wait.clone()).collect() }
    }

    pub async fn add(&self, app: &App, id: &str, request: AddWait) -> ApiResult<WaitAnswer> {
        let session = app.sessions.get(id)?;
        let tool = app.sessions.watched(id).and_then(|info| info.tool);
        if !tool.is_some_and(Tool::has_journal) {
            return Err(ApiError::conflict("wait_unavailable", "this session cannot be told"));
        }
        let minutes = request.minutes.unwrap_or(DEFAULT_MINUTES);
        if !(1..=MAX_MINUTES).contains(&minutes) {
            return Err(target_invalid("minutes must be between 1 and 720"));
        }
        let full = || ApiError::conflict("waits_full", "10 waits at most for a session");
        if self.count(id) >= MAX_PER_SESSION {
            return Err(full());
        }
        let target = request.target.trim();
        let (what, label, result) = self.look_up(app, &session, request.event, target).await?;
        if let Some(result) = result {
            return Ok(WaitAnswer { wait: None, result: Some(result) });
        }
        let now = now_ms();
        let wait = Wait {
            id: random_hex(8).map_err(|error| ApiError::internal("no random numbers", error))?,
            event: request.event,
            target: label,
            created_at_ms: now,
            until_ms: now + i64::from(minutes) * MINUTE_MS,
            note: request.note.map(|note| clean(&note, NOTE_LIMIT)).filter(|note| !note.is_empty()),
        };
        {
            let mut list = self.lock();
            if list.iter().filter(|one| one.session == id).count() >= MAX_PER_SESSION {
                return Err(full());
            }
            list.push(Stored { session: id.to_owned(), what, wait: wait.clone() });
            if let Err(error) = self.save(&list) {
                list.pop();
                return Err(ApiError::internal("the wait could not be saved", error));
            }
        }
        self.announce(&app.sessions, id);
        Ok(WaitAnswer { wait: Some(wait), result: None })
    }

    /// Ce qui est demandé, son nom à montrer, et son résultat si c'est déjà fait.
    async fn look_up(
        &self,
        app: &App,
        session: &Session,
        event: WaitEvent,
        target: &str,
    ) -> ApiResult<(What, String, Option<String>)> {
        match event {
            WaitEvent::Checks => {
                let digits = target.trim_start_matches('#');
                let number: u32 = digits
                    .parse()
                    .map_err(|_| target_invalid("a PR number is expected, such as 12"))?;
                let project = PathBuf::from(&session.cwd);
                let checks = github::checks(&app.paths.home, &project, number).await?;
                // Juste après un envoi, GitHub montre encore les contrôles du commit d'avant : seule
                // une PR qui n'est plus ouverte est connue tout de suite.
                let result = verdict(&checks).filter(|_| checks.state != PullState::Open);
                let what = What::Checks { project, repository: checks.repository, number };
                Ok((what, number.to_string(), result))
            }
            WaitEvent::Port => {
                let port = target.parse().ok().filter(|port| *port > 0);
                let port: u16 =
                    port.ok_or_else(|| target_invalid("a port number is expected, such as 3000"))?;
                let result = answers(port)
                    .await
                    .then(|| say!(fr: "le port {port} répond", en: "port {port} answers"));
                Ok((What::Port { port }, port.to_string(), result))
            }
            WaitEvent::Session => {
                let other = self.other(app, &session.id, target)?;
                let name = clean(&other.name, LABEL_LIMIT);
                // Au repos à l'instant de la demande : rien à observer.
                let result = finished(Some(&other), &name)
                    .filter(|(_, rest)| *rest <= team::REST_MS)
                    .map(|(result, _)| result);
                Ok((What::Session { session: other.id }, name, result))
            }
            WaitEvent::Command => {
                let plain = target.len() == 16 && target.bytes().all(|b| b.is_ascii_hexdigit());
                let folders = run_folders(app, &session.id);
                let name = plain.then(|| run_file(&folders, target, "name")).flatten();
                let (_, name) = name.ok_or_else(|| target_invalid("unknown run"))?;
                let name = clean(&String::from_utf8_lossy(&name), LABEL_LIMIT);
                let result = ended(&folders, target, &name);
                Ok((What::Command { run: target.to_owned() }, name, result))
            }
        }
    }

    fn other(&self, app: &App, id: &str, wanted: &str) -> ApiResult<Session> {
        let mut found = app.sessions.list();
        found.retain(|one| one.id != id && (one.id == wanted || team::same(&one.name, wanted)));
        if found.len() > 1 && !found.iter().any(|one| one.id == wanted) {
            return Err(target_invalid("several sessions have this name, give its identifier"));
        }
        found.sort_by_key(|one| one.id != wanted);
        let other = found.into_iter().next();
        let other =
            other.ok_or_else(|| ApiError::not_found("session_not_found", "no such session"))?;
        let tool = app.sessions.watched(&other.id).and_then(|info| info.tool);
        if !tool.is_some_and(Tool::has_journal) {
            return Err(target_invalid("this session does not tell when it has finished"));
        }
        if self.waits_on(&other.id, id) {
            return Err(target_invalid("this session is already waiting for yours"));
        }
        Ok(other)
    }

    /// `from` attend-elle `to`, directement ou non ?
    fn waits_on(&self, from: &str, to: &str) -> bool {
        let list = self.lock();
        let (mut next, mut seen) = (vec![from.to_owned()], HashSet::new());
        while let Some(one) = next.pop() {
            for stored in list.iter().filter(|stored| stored.session == one) {
                if let What::Session { session } = &stored.what {
                    if session == to {
                        return true;
                    }
                    if seen.insert(session.clone()) {
                        next.push(session.clone());
                    }
                }
            }
        }
        false
    }

    pub fn cancel(&self, sessions: &Sessions, id: &str, wait: &str) -> ApiResult<List> {
        {
            let mut list = self.lock();
            let at = list.iter().position(|one| one.session == id && one.wait.id == wait);
            let removed = list.remove(at.ok_or_else(unknown_wait)?);
            if let Err(error) = self.save(&list) {
                list.push(removed);
                return Err(ApiError::internal("the wait could not be removed", error));
            }
        }
        self.announce(sessions, id);
        Ok(self.read(id))
    }

    /// La session est fermée.
    pub fn forget(&self, app: &App, id: &str) {
        {
            let mut list = self.lock();
            let before = list.len();
            list.retain(|one| one.session != id);
            if list.len() == before {
                return;
            }
            if let Err(error) = self.save(&list) {
                tracing::error!(%error, "waits not saved");
            }
        }
        self.events.changed(Topic::Chat, Some(id.to_owned()));
        app.sessions.set_waits(id, 0);
    }

    /// Retire une attente finie, pour la prévenir. `None` si ce n'est plus à faire, ou si le retrait
    /// ne peut pas être noté : prévenir deux fois serait pire que tard.
    fn claim(&self, wait: &str) -> Option<Stored> {
        let mut list = self.lock();
        let at = list.iter().position(|one| one.wait.id == wait)?;
        let stored = list.remove(at);
        if let Err(error) = self.save(&list) {
            tracing::error!(%error, "waits not saved");
            list.insert(at, stored);
            return None;
        }
        Some(stored)
    }

    /// Rend `false` si la file de la session est pleine : à redire plus tard.
    fn tell(&self, app: &App, wait: &str, result: &str) -> bool {
        let Some(stored) = self.claim(wait) else { return true };
        let session = stored.session.clone();
        // L'avis entre dans la file avant que l'attente disparaisse : la session n'a jamais l'air finie.
        let told = app.queue.notify(app, &session, &notice(&stored, result));
        if let Err(error) = told {
            tracing::warn!(code = error.code, session, "a wait could not be told");
            if error.code == "queue_full" {
                let mut list = self.lock();
                list.push(stored);
                let _ = self.save(&list);
                return false;
            }
        }
        self.announce(&app.sessions, &session);
        true
    }
}

fn answer_text(app_reply: &WaitAnswer) -> String {
    match (&app_reply.wait, &app_reply.result) {
        (Some(wait), _) => say!(
            fr: "Attente {} enregistrée pour {} min. Finis ton tour : Merja t'écrira.",
            en: "Wait {} saved for {} min. End your turn: Merja will write to you.",
            wait.id,
            (wait.until_ms - wait.created_at_ms) / MINUTE_MS
        ),
        (None, result) => {
            say!(fr: "Déjà fait : {}.", en: "Already done: {}.", result.as_deref().unwrap_or_default())
        }
    }
}

/// Exécute une demande de la commande ou de l'outil MCP.
pub async fn order(app: &App, session: &str, order: Order) -> Reply {
    let done = match order {
        Order::Wait { event, target, minutes } => {
            let request = AddWait { event, target, minutes, note: None };
            app.waits.add(app, session, request).await.map(|answer| answer_text(&answer))
        }
        Order::Cancel { id } => app
            .waits
            .cancel(&app.sessions, session, &id)
            .map(|_| Said { fr: "Attente annulée.", en: "Wait canceled." }.now().to_owned()),
        Order::Topic { title, request } => {
            app.topics.propose(app, session, &title, &request).await.map(str::to_owned)
        }
    };
    match done {
        Ok(text) => Reply { ok: true, text },
        Err(error) => Reply { ok: false, text: refusal(&error) },
    }
}

fn refusal(error: &ApiError) -> String {
    match error.code {
        "github_tool_missing" => Said {
            fr: "gh n'est pas installé sur ce serveur.",
            en: "gh is not installed on this server.",
        }
        .now()
        .to_owned(),
        "github_signed_out" => {
            Said { fr: "gh n'est pas connecté à GitHub.", en: "gh is not signed in to GitHub." }
                .now()
                .to_owned()
        }
        "not_on_github" => Said {
            fr: "Ce dossier n'a pas de dépôt sur GitHub.",
            en: "This folder has no repository on GitHub.",
        }
        .now()
        .to_owned(),
        "waits_full" => {
            Said { fr: "Déjà 10 attentes : annules-en une.", en: "Already 10 waits: cancel one." }
                .now()
                .to_owned()
        }
        "pull_not_found" => Said {
            fr: "Aucune PR de ce numéro dans ce dépôt.",
            en: "No PR with this number in this repository.",
        }
        .now()
        .to_owned(),
        "session_not_found" => {
            Said { fr: "Aucune session de ce nom.", en: "No session with this name." }
                .now()
                .to_owned()
        }
        _ => say!(fr: "Refusé : {error}", en: "Refused: {error}"),
    }
}

/// Les deux outils MCP d'attente, donnés à toute session Claude ou Codex.
#[must_use]
pub fn tools() -> Vec<Value> {
    let text = json!({ "type": "string" });
    vec![
        json!({
            "name": "notify_when",
            "description": Said { fr: "Merja t'écrit quand c'est fini, au lieu de vérifier en boucle.", en: "Merja writes to you when it is done, so never poll." }.now(),
            "inputSchema": { "type": "object", "required": ["event", "target"], "properties": {
                "event": { "enum": ["checks", "port", "session", "command"] },
                "target": { "type": "string", "description": Said { fr: "PR, port, nom de session ou run", en: "PR, port, session name or run" }.now() },
                "minutes": { "type": "integer" },
            } },
        }),
        json!({
            "name": "cancel_notice",
            "description": Said { fr: "Annule une attente.", en: "Cancels a wait." }.now(),
            "inputSchema": { "type": "object", "required": ["id"], "properties": { "id": text } },
        }),
    ]
}

/// Consignes du serveur MCP.
pub const GUIDE: Said = Said {
    fr: "Pour attendre, jamais de boucle ni de sleep : appelle notify_when, puis finis \
    ton tour. Merja t'écrit quand c'est prêt.",
    en: "To wait, never loop or sleep: call notify_when, then end your turn. Merja writes to you when it \
        is ready.",
};

/// Les mêmes pour Codex, qui n'en montre que les 250 premiers caractères au modèle. `command` : chemin
/// de `via-merja`, qu'il n'a pas dans son PATH. `more` : une consigne d'une ligne, ou rien.
#[must_use]
pub fn codex_guide(command: &Path, more: &str) -> String {
    say!(
        fr: "Pour attendre, ni boucle ni sleep : notify_when, puis finis ton tour, Merja t'écrira. {more}\
             Tests, build ou commande longue : passe par `{} commande args`, sortie abrégée (`--later` \
             avant la commande : Merja t'écrit à la fin).",
        en: "To wait, no loop or sleep: notify_when, then end your turn, Merja will write. {more}\
             Tests, build or long command: run it with `{} command args`, short output (`--later` \
             before the command: Merja writes when it ends).",
        command.display()
    )
}

/// Appel d'un des outils donnés à toute session. `None` : ce n'en est pas un.
pub async fn call(
    app: &App,
    session: &str,
    name: &str,
    arguments: &Value,
) -> Option<Result<String, String>> {
    let text = |key: &str| {
        let value = &arguments[key];
        value.as_str().map_or_else(|| value.as_u64().map(|n| n.to_string()), |s| Some(s.to_owned()))
    };
    let request = match name {
        "notify_when" => {
            let event = serde_json::from_value(arguments["event"].clone()).ok();
            let minutes = arguments["minutes"].as_u64().map(|n| u32::try_from(n).unwrap_or(0));
            event.zip(text("target")).map(|(event, target)| Order::Wait { event, target, minutes })
        }
        "cancel_notice" => text("id").map(|id| Order::Cancel { id }),
        "new_topic" => {
            let both = text("title").zip(text("request"));
            both.map(|(title, request)| Order::Topic { title, request })
        }
        _ => return None,
    };
    let Some(request) = request else {
        return Some(Err(Said { fr: "Arguments incomplets.", en: "Missing arguments." }
            .now()
            .to_owned()));
    };
    let reply = order(app, session, request).await;
    Some(if reply.ok { Ok(reply.text) } else { Err(reply.text) })
}

#[derive(Default)]
struct Seen {
    /// Depuis quand la session attendue est au repos, par attente.
    resting: HashMap<String, i64>,
    ports: HashMap<String, i64>,
    /// Attentes que la file de leur session, pleine, a refusées, et quand.
    refused: HashMap<String, i64>,
    swept_ms: i64,
    checks: HashMap<(String, u32), Poll>,
}

struct Poll {
    last_ms: i64,
    reading: Option<JoinHandle<Option<String>>>,
}

/// Surveille les attentes, et lit les dépôts.
pub async fn watch(app: Weak<App>) {
    let mut seen = Seen::default();
    loop {
        tokio::time::sleep(TICK).await;
        let Some(app) = app.upgrade() else { return };
        receive(&app);
        look(&app, &mut seen).await;
    }
}

/// Demandes déposées dans les dossiers des sessions.
fn receive(app: &Arc<App>) {
    for (session, folder) in app.sessions.drops() {
        for (stem, content) in dropbox::take(&folder) {
            let (app, session, folder) = (Arc::clone(app), session.clone(), folder.clone());
            // Une lecture de GitHub ne retient pas les autres attentes.
            tokio::spawn(async move {
                let read = content.and_then(|content| serde_json::from_slice(&content).ok());
                let reply = match read {
                    Some(request) => order(&app, &session, request).await,
                    None => Reply {
                        ok: false,
                        text: Said { fr: "Demande illisible.", en: "Unreadable request." }
                            .now()
                            .to_owned(),
                    },
                };
                let Ok(reply) = serde_json::to_vec(&reply) else { return };
                let _ = dropbox::put(&folder, &format!("{stem}.rep"), &reply);
            });
        }
    }
}

/// Les journaux d'un dépôt ne sont connus que d'ici ; les autres partent avec ceux des fichiers.
const SWEEP_EVERY_MS: i64 = 60 * MINUTE_MS;

async fn look(app: &Arc<App>, seen: &mut Seen) {
    if now_ms() - seen.swept_ms >= SWEEP_EVERY_MS {
        seen.swept_ms = now_ms();
        for (_, folder) in app.sessions.drops() {
            shortcmd::sweep_folder(&folder.join("runs"));
        }
    }
    let list = app.waits.lock().clone();
    let now = now_ms();
    let held = |id: &String| list.iter().any(|one| one.wait.id == *id);
    seen.resting.retain(|id, _| held(id));
    seen.ports.retain(|id, _| held(id));
    seen.refused.retain(|id, at| held(id) && now - *at < REFUSED_MS);
    seen.checks.retain(|(repository, number), _| {
        list.iter().any(|one| {
            matches!(&one.what, What::Checks { repository: r, number: n, .. }
                if r == repository && n == number)
        })
    });
    let mut read = HashMap::new();
    for stored in &list {
        let id = &stored.wait.id;
        if app.sessions.get(&stored.session).is_err() {
            app.waits.forget(app, &stored.session);
            continue;
        }
        if seen.refused.contains_key(id) {
            continue;
        }
        let result = match &stored.what {
            What::Port { port } => {
                let last = seen.ports.entry(id.clone()).or_insert(now);
                if now - *last >= PORT_EVERY_MS {
                    *last = now;
                    answers(*port)
                        .await
                        .then(|| say!(fr: "le port {port} répond", en: "port {port} answers"))
                } else {
                    None
                }
            }
            What::Session { session } => {
                let target = app.sessions.get(session).ok();
                match finished(target.as_ref(), &stored.wait.target) {
                    Some((result, rest)) => {
                        let since = *seen.resting.entry(id.clone()).or_insert(now);
                        (now - since >= rest).then_some(result)
                    }
                    None => {
                        seen.resting.remove(id);
                        None
                    }
                }
            }
            What::Command { run } => {
                ended(&run_folders(app, &stored.session), run, &stored.wait.target)
            }
            What::Checks { project, repository, number } => {
                let key = (repository.clone(), *number);
                if let Some(result) = read.get(&key) {
                    Option::clone(result)
                } else {
                    // La plus jeune des attentes d'une même PR fixe le rythme de sa lecture.
                    let age = list.iter().filter(|one| one.what == stored.what);
                    let age = age.map(|one| now - one.wait.created_at_ms).min().unwrap_or(0);
                    let poll = seen
                        .checks
                        .entry(key.clone())
                        .or_insert(Poll { last_ms: stored.wait.created_at_ms, reading: None });
                    let mut result = None;
                    if poll.reading.as_ref().is_some_and(JoinHandle::is_finished) {
                        if let Some(reading) = poll.reading.take() {
                            result = reading.await.ok().flatten();
                        }
                    } else if poll.reading.is_none() && now - poll.last_ms >= checks_interval(age) {
                        poll.last_ms = now;
                        let (home, project) = (app.paths.home.clone(), project.clone());
                        let number = *number;
                        poll.reading = Some(tokio::spawn(async move {
                            verdict(&github::checks(&home, &project, number).await.ok()?)
                        }));
                    }
                    read.insert(key, result.clone());
                    result
                }
            }
        };
        let expired = || (now >= stored.wait.until_ms).then(|| expired(stored));
        if let Some(result) = result.or_else(expired)
            && !app.waits.tell(app, id, &result)
        {
            seen.refused.insert(id.clone(), now);
        }
    }
}

#[cfg(test)]
mod tests;
