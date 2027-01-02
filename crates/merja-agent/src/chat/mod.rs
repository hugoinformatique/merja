//! Fil d'une session, lu dans ce que Claude Code et Codex notent eux-mêmes.
//!
//! La session reste celle du terminal. Un fil naît à la première lecture, ou avec la première
//! demande, et s'oublie quand plus personne ne le lit. Ce qu'annoncent les hooks est gardé à part.

pub(crate) mod claude;
pub mod codex;
mod dialog;
mod effort;
mod folder;
mod follow;
pub mod hook;
mod outside;
pub(crate) mod reader;
pub mod thread;

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError, Weak};
use std::time::{Duration, Instant};

use merja_protocol::chat::{
    Chat, ChatAgent, ChatCommand, ChatContent, ChatReply, ChatRequest, ChatState, ToolState,
};
use merja_protocol::sessions::{ChatAccess, InputStep, PermissionMode, SessionAgent, WaitingKind};
use merja_protocol::system::Topic;
use merja_protocol::tools::ToolId;
use serde::Deserialize;
use serde_json::Value;
use tokio::sync::oneshot;
use utoipa::IntoParams;

use self::claude::agents::Agents;
use self::claude::requests::Asked;
use self::claude::{Journal, Live};
use self::codex::Outgoing;
use self::dialog::Dialog;
use self::follow::CodexView;
use self::hook::HookCall;
use self::outside::{Outside, Shown, awaited};
use crate::config::Config;
use crate::error::{ApiError, ApiResult};
use crate::events::Events;
use crate::images;
use crate::language::Said;
use crate::paths::Paths;
use crate::points;
use crate::present::Tool;
use crate::sessions::{Asked as Awaited, Sessions, Watched};
use crate::team;
use crate::tmux::server::Tmux;
use crate::util::now_ms;
use crate::{run, tools};

/// Rythme de lecture des journaux ; les changements d'un même battement partent ensemble.
const TICK: Duration = Duration::from_millis(150);
/// L'écran n'est relu qu'un battement sur trois.
const SCREEN_EVERY: u32 = 3;
const FORGOTTEN: Duration = Duration::from_secs(600);
/// Un sous-agent terminé reste un moment sous sa session, le temps de le remarquer.
const AGENT_SHOWN: Duration = Duration::from_secs(600);
/// Un fil sans lecteur s'ouvre quand un sous-agent vient d'écrire.
const AGENT_STIRRING: Duration = Duration::from_secs(60);
/// Rythme de cette recherche.
const AGENTS_EVERY: Duration = Duration::from_secs(2);
/// Rythme de lecture des écrans de démarrage.
const FOLDERS_EVERY: Duration = Duration::from_millis(500);
/// Entre le collage et Entrée : l'outil doit avoir pris le texte.
const PASTE_PAUSE: Duration = Duration::from_millis(150);
/// Jointe une fois au premier message de Gemini et Vibe ; retirée du fil montré par les apps.
pub(crate) const NOTE: Said = Said {
    fr: "[Merja : pour attendre, ni boucle ni sleep : lance `merja wait port 3000` (ou `checks 12` pour une PR, `session nom`) puis finis ton tour, un message te relancera.]",
    en: "[Merja: to wait, no loop or sleep: run `merja wait port 3000` (or `checks 12` for a PR, `session name`) then end your turn, a message will resume you.]",
};
/// La même, pour une session qui lance ses commandes sans demander. Ailleurs, `via-merja` ferait
/// redemander des autorisations déjà données : il n'est pas proposé.
pub(crate) const FREE_NOTE: Said = Said {
    fr: "[Merja : pour attendre, ni boucle ni sleep : lance `merja wait port 3000` (ou `checks 12` pour une PR, `session nom`) puis finis ton tour, un message te relancera. Tests, build : lance-les par `via-merja commande`, sortie abrégée.]",
    en: "[Merja: to wait, no loop or sleep: run `merja wait port 3000` (or `checks 12` for a PR, `session name`) then end your turn, a message will resume you. Tests, build: run them with `via-merja command`, short output.]",
};
/// Rappel joint à une demande quand la conversation est assez lourde pour qu'un autre sujet mérite sa
/// propre session. **Constaté** avec Claude Code, Codex et Vibe : dite une fois au début, la consigne
/// est oubliée. Claude Code le reçoit par son hook, les autres dans le message, d'où il est retiré.
pub(crate) const TOPIC_TOOL: Said = Said {
    fr: "[Merja : compare d'abord cette demande au sujet de la conversation, qui est déjà longue. Un travail sans rapport : ne le commence pas, ta première action est l'outil `new_topic` de merja (un titre, la demande entière), et fais ce qu'il répond. Même sujet ou simple question : réponds sans en parler.]",
    en: "[Merja: first compare this request with the topic of this conversation, which is already long. Unrelated work: do not start it, your first action is merja’s `new_topic` tool (a title, the whole request), then do what it answers. Same topic or a simple question: answer without mentioning this.]",
};
/// Le même, pour Gemini et Vibe.
pub(crate) const TOPIC_NOTE: Said = Said {
    fr: "[Merja : compare d'abord cette demande au sujet de la conversation, qui est déjà longue. Un travail sans rapport : ne le commence pas, ta première action est `merja topic <<'FIN'` (une ligne de titre, la demande entière, puis FIN), et fais ce qu'il répond. Même sujet ou simple question : réponds sans en parler.]",
    en: "[Merja: first compare this request with the topic of this conversation, which is already long. Unrelated work: do not start it, your first action is `merja topic <<'END'` (a title line, the whole request, then END), and do what it answers. Same topic or a simple question: answer without mentioning this.]",
};

/// Le message sans les notes que Merja y a jointes, dans la langue du jour où elles l'ont été.
pub(crate) fn unnoted(text: &str) -> &str {
    let mut text = text.trim_end();
    while let Some(rest) = [NOTE, FREE_NOTE, TOPIC_NOTE, TOPIC_TOOL]
        .into_iter()
        .flat_map(|note| note.all())
        .find_map(|note| text.strip_suffix(note))
    {
        text = rest.trim_end();
    }
    text
}

const MESSAGE_LIMIT: usize = 100_000;
/// Le journal peut s'écrire après l'annonce de la fin du tour : le texte provisoire l'attend.
const LINGER: Duration = Duration::from_secs(2);
/// Une attente que ni hook ni journal n'explique est montrée passé ce délai.
const UNHEARD: Duration = Duration::from_secs(3);
/// Deux touches trop proches n'en feraient qu'une pour certains outils.
/// Passé ce délai, une réponse que l'outil n'a pas prise est à redonner : la demande revient.
const TAKEN: Duration = Duration::from_secs(8);
const KEY_PAUSE: Duration = Duration::from_millis(40);
const MAX_STEPS: usize = 200;
const COMMANDS_KEPT: Duration = Duration::from_secs(300);
const TMUX_LIMIT: Duration = Duration::from_secs(10);
/// Écran immobile pendant ce temps : l'outil a fini de s'afficher.
const SETTLED: Duration = Duration::from_millis(1_200);

/// Ce que l'app connaît déjà du fil.
#[derive(Debug, Default, Deserialize, IntoParams)]
#[into_params(parameter_in = Query)]
pub struct Position {
    pub epoch: Option<String>,
    pub since: Option<u64>,
    /// Donne les éléments placés avant celui-ci.
    pub before: Option<u64>,
}

#[derive(Debug)]
struct View {
    main: Journal,
    agents: Agents,
    read_at: Instant,
    /// Dernière révision annoncée à l'app.
    announced: u64,
}

#[derive(Debug)]
struct Pending {
    request: ChatRequest,
    asked: Asked,
    /// Appel du journal auquel la demande correspond.
    call: Option<String>,
    /// Le dialogue a été vu à l'écran : sa disparition veut alors dire quelque chose.
    seen: bool,
    missed: u8,
    retry: bool,
    answer: oneshot::Sender<Option<Value>>,
}

/// Réponse partie, que l'outil n'a pas encore notée.
#[derive(Debug)]
struct Answered {
    request: String,
    /// Début de l'attente à laquelle elle répond.
    since_ms: i64,
    at: Instant,
}

/// État d'une session Claude Code.
#[derive(Debug, Default)]
struct Watch {
    /// Terminal observé : un autre veut dire que l'outil a été relancé.
    hub: usize,
    /// Journal annoncé par les hooks, qui change après `/clear`.
    transcript: Option<PathBuf>,
    started: bool,
    busy: bool,
    /// Le dernier tour s'est arrêté sur la limite du compte.
    limited: bool,
    working_seen: bool,
    idle: u8,
    /// Depuis quand l'outil ne travaille plus.
    quiet: Option<Instant>,
    live: Vec<Live>,
    pending: Vec<Pending>,
    view: Option<View>,
    codex: Option<CodexView>,
    outside: Option<Outside>,
    /// L'outil a été lancé hors de Merja : ses demandes se lisent dans son journal et à l'écran.
    visitor: bool,
    /// Dernier dialogue lu, avec le début de l'attente pendant laquelle il l'a été.
    dialog: Option<(i64, Option<Dialog>)>,
    visitor_shown: Option<Shown>,
    /// Demande réglée depuis l'app, tant que l'outil ne l'a pas noté.
    answered: Option<Answered>,
    /// Dernière demande réglée par son hook.
    settled: Option<Instant>,
}

/// Commandes par compte et dossier, avec l'heure de leur lecture.
type Listed = HashMap<(PathBuf, PathBuf), (Instant, Vec<ChatCommand>)>;

#[derive(Debug)]
struct Inner {
    paths: Paths,
    sessions: Arc<Sessions>,
    events: Events,
    config: Arc<Config>,
    watches: Mutex<HashMap<String, Arc<Mutex<Watch>>>>,
    /// Dossiers à approuver, par session.
    folders: Mutex<HashMap<String, ChatRequest>>,
    /// Deux messages ne doivent pas se coller dans le même champ.
    sending: tokio::sync::Mutex<()>,
    commands: Mutex<Listed>,
    points: Arc<points::Store>,
}

#[derive(Debug)]
pub struct Chats(Arc<Inner>);

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Ce que montre le bas de l'écran : un dialogue ouvert, un travail en cours.
#[derive(Debug, Clone, Copy, Default)]
struct Screen {
    dialog: bool,
    working: bool,
}

async fn tmux(tmux: &Tmux, args: &[&str]) -> Option<String> {
    let output = run::capture(tmux.command().args(args), TMUX_LIMIT).await.ok()?;
    output.success.then(|| output.text())
}

/// Comme [`tmux`], avec un texte donné par l'entrée standard : la liste des processus montre les
/// arguments à tous les utilisateurs du serveur.
async fn tmux_feed(tmux: &Tmux, args: &[&str], input: &str) -> Option<()> {
    use tokio::io::AsyncWriteExt;
    let mut command = tmux.command();
    command.args(args).stdin(std::process::Stdio::piped());
    command.stdout(std::process::Stdio::null()).stderr(std::process::Stdio::null());
    let feed = async {
        let mut child = command.spawn().ok()?;
        let mut stdin = child.stdin.take()?;
        stdin.write_all(input.as_bytes()).await.ok()?;
        drop(stdin);
        child.wait().await.ok()?.success().then_some(())
    };
    tokio::time::timeout(TMUX_LIMIT, feed).await.ok()?
}

async fn screen(server: Option<&Tmux>, session: &str) -> Option<Screen> {
    look_at(server, session).await.map(|(screen, _)| screen)
}

async fn look_at(server: Option<&Tmux>, session: &str) -> Option<(Screen, Option<Dialog>)> {
    let target = format!("={session}:");
    let text = tmux(server?, &["capture-pane", "-p", "-t", &target]).await?;
    let lines = text.lines().filter(|line| !line.trim().is_empty());
    // Seul le pied compte : la conversation peut citer ces mots.
    let foot = lines.rev().take(3).collect::<Vec<_>>().join("\n").to_lowercase();
    let seen = Screen { dialog: dialog::waits(&text), working: foot.contains("esc to interrupt") };
    Some((seen, dialog::read(&text)))
}

/// Sous-agents à montrer sous la session : ceux qui travaillent et ceux qui viennent de finir.
fn shown(agents: &[ChatAgent]) -> Vec<SessionAgent> {
    let since = now_ms() - i64::try_from(AGENT_SHOWN.as_millis()).unwrap_or(i64::MAX);
    agents
        .iter()
        .filter(|agent| {
            agent.state == ToolState::Running || agent.ended_at_ms.is_some_and(|at| at > since)
        })
        .map(|agent| SessionAgent {
            id: agent.id.clone(),
            kind: agent.kind.clone(),
            title: agent.title.clone(),
            state: agent.state,
            started_at_ms: agent.started_at_ms,
            ended_at_ms: agent.ended_at_ms,
        })
        .collect()
}

fn unavailable() -> ApiError {
    ApiError::not_found("chat_unavailable", "this session has no conversation")
}

fn ambiguous() -> ApiError {
    ApiError::conflict(
        "conversation_ambiguous",
        "several conversations could be the one in this terminal",
    )
}

fn unknown() -> ApiError {
    ApiError::not_found("session_not_found", "unknown session")
}

fn interrupted() -> ApiError {
    ApiError::conflict("session_interrupted", "the session must be reopened first")
}

fn pending_request() -> ApiError {
    ApiError::conflict("request_pending", "a question is waiting for an answer")
}

fn starting() -> ApiError {
    ApiError::conflict("session_starting", "the tool has not started yet")
}

fn quit() -> ApiError {
    ApiError::conflict("tool_closed", "the tool has left the terminal")
}

fn closed() -> ApiError {
    ApiError::conflict("request_closed", "this request was already answered")
}

/// Texte prêt à être collé : un caractère de contrôle sortirait du collage et agirait sur l'outil.
pub fn pasteable(text: &str) -> ApiResult<String> {
    let text = typeable(text);
    if text.trim().is_empty() || text.len() > MESSAGE_LIMIT {
        return Err(ApiError::invalid("invalid_message", "the message is empty or too long"));
    }
    Ok(text)
}

fn typeable(text: &str) -> String {
    let text = text.replace("\r\n", "\n").replace('\r', "\n");
    text.chars().filter(|c| !c.is_control() || matches!(c, '\n' | '\t')).collect()
}

impl Watch {
    /// Oublie ce qui valait pour l'ancien terminal.
    fn follow(&mut self, info: &Watched) {
        let hub = info.hub.as_ref().map_or(0, |hub| Arc::as_ptr(hub) as usize);
        if self.hub != hub {
            if self.hub != 0 {
                self.release(|_| true);
                (self.transcript, self.started) = (None, false);
                self.live.clear();
            }
            (self.hub, self.busy, self.working_seen) = (hub, false, false);
            self.limited = false;
        }
        // Dans le même terminal, un outil lancé à la main a pris la suite d'un autre, ou l'inverse.
        if self.visitor != info.visitor {
            self.release(|_| true);
            self.live.clear();
            (self.transcript, self.started, self.busy) = (None, false, false);
            (self.visitor, self.visitor_shown, self.answered) = (info.visitor, None, None);
        }
    }

    /// Dialogue lu pendant cette attente. Un écran lu pendant la précédente montre une demande déjà
    /// réglée.
    fn looked(&self, since_ms: i64) -> Option<&Option<Dialog>> {
        self.dialog.as_ref().filter(|(since, _)| *since == since_ms).map(|(_, dialog)| dialog)
    }

    /// Demande que ses hooks n'ont pas transmise : outil lancé hors de Merja, ou dialogue que Claude
    /// Code ne confie à aucun hook.
    fn unheard(&mut self, info: &Watched) {
        let waiting = info.doing.waiting.filter(|_| info.hub.is_some() && !info.quit);
        let since_ms = info.doing.since_ms.unwrap_or(0);
        // Entre la réponse et ce que l'outil en note, l'ancienne attente se lit encore.
        let recent = self.settled.is_some_and(|at| at.elapsed() < UNHEARD);
        let early = now_ms() - since_ms < i64::try_from(UNHEARD.as_millis()).unwrap_or(0);
        let heard = !info.visitor && (!self.pending.is_empty() || recent || early);
        let Some(waiting) = waiting.filter(|_| !heard) else {
            self.visitor_shown = None;
            if waiting.is_none() {
                self.answered = None;
            }
            return;
        };
        let looked = self.looked(since_ms);
        if looked.is_none() && early {
            self.visitor_shown = None;
            return;
        }
        let dialog = looked.cloned().flatten();
        // Un outil qui ne date pas son attente la garde depuis qu'elle a été vue.
        let first = || {
            let shown = self.visitor_shown.as_ref().map(|known| known.request.at_ms);
            shown.or(self.answered.as_ref().map(|one| one.since_ms)).unwrap_or_else(now_ms)
        };
        let since_ms = if since_ms > 0 { since_ms } else { first() };
        if self.answered.as_ref().is_some_and(|one| one.at.elapsed() > TAKEN) {
            self.answered = None;
        }
        // Une lecture manquée de l'écran ne retire pas une demande déjà complète, et n'en refait pas
        // une de celle qui vient d'être réglée.
        let kept = self
            .visitor_shown
            .as_ref()
            .is_some_and(|known| known.request.at_ms == since_ms && !known.request.terminal);
        let settled = self.answered.as_ref().is_some_and(|one| one.since_ms == since_ms);
        if dialog.is_none() && (kept || settled) {
            return;
        }
        let Some(view) = &self.view else { return };
        let open = view.main.parser.calls().iter().filter(|call| !call.done);
        let open: Vec<(&str, Asked)> =
            open.map(|call| (call.id.as_str(), Asked::noted(&call.name, &call.input))).collect();
        let asks = |asked: &Asked| asked.tool == claude::requests::QUESTION;
        let call = if waiting == WaitingKind::Question {
            open.iter().rfind(|(_, asked)| asks(asked))
        } else {
            // Une commande déjà permise peut tourner pendant qu'une autre attend, et un sous-agent
            // demander à la place du sien : l'écran tranche.
            let mut calls = open.iter().filter(|(_, asked)| !asks(asked));
            match &dialog {
                Some(dialog) => calls.find(|(_, asked)| asked.cited(dialog)),
                None => calls.next().filter(|_| calls.next().is_none()),
            }
        };
        let read = dialog.clone().filter(|_| waiting == WaitingKind::Question);
        let shown = if let Some((id, asked)) = call {
            asked.shown((*id).to_owned(), since_ms, &info.cwd, dialog)
        } else if let Some(shown) = read.and_then(|dialog| outside::question(since_ms, dialog)) {
            shown
        } else if early {
            // L'outil n'a pas fini de l'écrire ou de l'afficher.
            return;
        } else {
            // Un sous-agent, un menu : l'écran seul dit de quoi il s'agit.
            let mark = dialog.as_ref().map(Dialog::mark).unwrap_or_default();
            let id = format!("screen:{since_ms}:{mark}");
            outside::from_screen(id, since_ms, "Claude Code", dialog)
        };
        if self.answered.as_ref().is_some_and(|one| one.request == shown.request.id) {
            self.visitor_shown = None;
            return;
        }
        self.answered = None;
        // L'outil note son attente avant de la dessiner : le terminal n'est proposé que si rien d'autre
        // ne vient. Une autre demande remplace toujours la précédente.
        if !shown.request.terminal || !early {
            self.visitor_shown = Some(shown);
        } else {
            self.visitor_shown.take_if(|known| known.request.id != shown.request.id);
        }
    }

    /// Ce qui attend, avec ou sans fil ouvert.
    fn awaited(&self, info: &Watched) -> Option<Awaited> {
        let requests: Vec<ChatRequest> =
            self.pending.iter().map(|pending| pending.request.clone()).collect();
        awaited(&requests).or_else(|| {
            // Le dialogue fermé, l'outil met un instant à le noter.
            let known = self.visitor_shown.is_some() || (info.visitor && self.answered.is_none());
            let kind = info.doing.waiting.filter(|_| known && !info.quit)?;
            Some(Awaited { kind, since_ms: info.doing.since_ms.unwrap_or_else(now_ms) })
        })
    }

    /// Rend la main au terminal pour les demandes choisies : leur hook sort sans rien dire.
    fn release(&mut self, gone: impl Fn(&Pending) -> bool) {
        let (released, kept): (Vec<_>, Vec<_>) =
            std::mem::take(&mut self.pending).into_iter().partition(gone);
        self.pending = kept;
        if !released.is_empty() {
            self.settled = Some(Instant::now());
        }
        for pending in released {
            let _ = pending.answer.send(None);
        }
    }

    fn journal_path(&self, info: &Watched) -> Option<PathBuf> {
        self.transcript.clone().or_else(|| {
            claude::transcript(info.config_dir.as_ref()?, info.conversation_id.as_ref()?)
        })
    }

    /// Lit ce qui est nouveau et met le fil à jour.
    fn refresh(&mut self, info: &Watched) {
        let path = self.journal_path(info);
        let Some(view) = &mut self.view else { return };
        if let Some(path) = &path
            && view.main.tail.path() != path
        {
            let mut thread = std::mem::take(&mut view.main.thread);
            if !view.main.tail.path().as_os_str().is_empty() {
                thread.reset();
                view.agents = Agents::default();
            }
            view.main = Journal::new(path.clone(), &info.cwd);
            view.main.thread = thread;
        }
        view.main.read(&mut self.live);
        if let Some(busy) = view.main.parser.busy.take() {
            self.busy = busy;
        }
        let running = info.hub.is_some() && !info.quit;
        if let Some(busy) = info.doing.busy.filter(|_| info.visitor) {
            self.busy = busy;
        }
        if !running {
            self.busy = false;
            view.main.parser.stop_calls(None, &mut view.main.thread);
        }
        view.agents.read(view.main.tail.path(), &info.cwd);
        let agents = view.agents.list(&mut view.main, running.then_some(info.reopened_at_ms));

        let (thread, parser) = (&mut view.main.thread, &view.main.parser);
        self.quiet = (!self.busy).then(|| self.quiet.unwrap_or_else(Instant::now));
        let expected = running && self.quiet.is_none_or(|since| since.elapsed() < LINGER);
        self.live.retain(|live| {
            let text = live.text();
            // Un tour fini sans ligne au journal : le texte provisoire disparaît.
            let kept = expected && !parser.knows(&text);
            if !kept {
                thread.remove(&live.id());
            } else if !text.trim().is_empty() {
                let content = ChatContent::Assistant { text, streaming: !live.done };
                thread.put(&live.id(), Some(now_ms()), content);
            }
            kept
        });

        self.settle();
        self.unheard(info);
        let Some(view) = &mut self.view else { return };
        let thread = &mut view.main.thread;
        let written = !view.main.tail.path().as_os_str().is_empty();
        thread.set_state(if info.hub.is_none() {
            ChatState::Interrupted
        } else if info.quit {
            ChatState::Closed
        } else if info.visitor {
            let known = info.conversation_id.is_some();
            if known { ChatState::Ready } else { ChatState::Starting }
        } else if !info.hooks {
            ChatState::ReadOnly
        } else if self.started || info.started || written {
            ChatState::Ready
        } else {
            ChatState::Starting
        });
        thread.set_busy(self.busy);
        let pending = self.pending.iter().map(|pending| pending.request.clone());
        let shown = self.visitor_shown.iter().map(|shown| shown.request.clone());
        thread.set_requests(pending.chain(shown).collect());
        thread.set_agents(agents);
    }

    /// Retrouve dans le journal l'appel de chaque demande, et libère celles qui ont leur résultat.
    fn settle(&mut self) {
        let Some(view) = &self.view else { return };
        let mut claimed: Vec<String> =
            self.pending.iter().filter_map(|pending| pending.call.clone()).collect();
        let mut done = Vec::new();
        for pending in &mut self.pending {
            let journal = match &pending.request.agent_id {
                Some(agent) => view.agents.0.get(agent).map(|agent| &agent.journal),
                None => Some(&view.main),
            };
            let Some(calls) = journal.map(|journal| journal.parser.calls()) else { continue };
            if pending.call.is_none() {
                let asked = &pending.asked;
                let free =
                    |call: &&claude::Call| call.name == asked.tool && !claimed.contains(&call.id);
                let same = |call: &&claude::Call| free(call) && call.input == asked.input;
                let mut open = calls.iter().filter(|call| !call.done && free(call));
                let only = open.next().filter(|_| open.next().is_none());
                let found = calls.iter().find(|call| !call.done && same(call)).or(only);
                // Représentée après un redémarrage, elle a pu être réglée entre-temps.
                let found =
                    found.or_else(|| calls.iter().rev().find(|call| pending.retry && same(call)));
                if let Some(call) = found {
                    claimed.push(call.id.clone());
                    pending.call = Some(call.id.clone());
                }
            }
            let finished =
                calls.iter().any(|call| Some(&call.id) == pending.call.as_ref() && call.done);
            if finished {
                done.push(pending.request.id.clone());
            }
        }
        self.release(|pending| done.contains(&pending.request.id));
    }

    /// Ce que l'écran apprend : une demande réglée au terminal, un travail arrêté sans un mot.
    fn look(&mut self, screen: Screen) {
        for pending in &mut self.pending {
            pending.seen |= screen.dialog;
            pending.missed = if pending.seen && !screen.dialog { pending.missed + 1 } else { 0 };
        }
        self.release(|pending| pending.missed >= 2);
        if screen.working {
            (self.working_seen, self.idle) = (true, 0);
        } else if self.busy && self.working_seen && !screen.dialog && self.pending.is_empty() {
            self.idle += 1;
            if self.idle >= 3 {
                (self.busy, self.working_seen) = (false, false);
            }
        }
    }

    fn open(&mut self, info: &Watched) -> &mut View {
        self.view.get_or_insert_with(|| View {
            main: Journal::new(PathBuf::new(), &info.cwd),
            agents: Agents::default(),
            read_at: Instant::now(),
            announced: 0,
        })
    }
}

/// Demande en attente côté hook. Abandonnée (hook tué avec la session), elle est retirée.
struct Waiting {
    inner: Arc<Inner>,
    session: String,
    answer: Option<oneshot::Receiver<Option<Value>>>,
}

impl Drop for Waiting {
    fn drop(&mut self) {
        self.answer = None;
        let watch = lock(&self.inner.watches).get(&self.session).cloned();
        let Some(watch) = watch else { return };
        let mut watch = lock(&watch);
        let before = watch.pending.len();
        watch.pending.retain(|pending| !pending.answer.is_closed());
        if watch.pending.len() != before {
            let requests: Vec<ChatRequest> =
                watch.pending.iter().map(|pending| pending.request.clone()).collect();
            self.inner.sessions.set_waiting(&self.session, awaited(&requests));
        }
    }
}

impl Inner {
    fn watch(&self, session: &str) -> Arc<Mutex<Watch>> {
        Arc::clone(lock(&self.watches).entry(session.to_owned()).or_default())
    }

    /// La session, si elle tient une conversation.
    fn conversation(&self, session: &str) -> ApiResult<Watched> {
        let info = self.sessions.watched(session).ok_or_else(unknown)?;
        match info.tool {
            Some(tool) if tool.has_journal() => Ok(info),
            _ => Err(unavailable()),
        }
    }

    fn codex<T>(
        self: &Arc<Self>,
        session: &str,
        info: &Watched,
        with: impl FnOnce(&mut CodexView) -> T,
    ) -> T {
        let watch = self.watch(session);
        let mut watch = lock(&watch);
        let view = follow::open(self, session, &mut watch.codex, info);
        view.read_at = Instant::now();
        with(view)
    }

    /// Les sessions Codex en marche sont suivies même sans lecteur : une demande doit se voir.
    fn follow_codex(self: &Arc<Self>) {
        for session in self.sessions.list() {
            let Some(info) = self.sessions.watched(&session.id) else { continue };
            if info.tool != Some(Tool::Codex) {
                if let Some(watch) = lock(&self.watches).get(&session.id).cloned() {
                    lock(&watch).codex = None;
                }
                continue;
            }
            let watch = self.watch(&session.id);
            let mut watch = lock(&watch);
            if info.hub.is_some() && info.conversation_id.is_some() {
                let view = follow::open(self, &session.id, &mut watch.codex, &info);
                let (busy, limited, agents) = lock(&view.thread).work();
                self.sessions.set_work(&session.id, Some(busy), limited, shown(&agents));
            } else {
                if info.hub.is_none() {
                    self.sessions.set_waiting(&session.id, None);
                }
                let forgotten = |view: &CodexView| view.read_at.elapsed() > FORGOTTEN;
                if watch.codex.as_ref().is_some_and(forgotten) {
                    watch.codex = None;
                }
            }
        }
    }

    /// Met à jour le fil, et prévient l'app si quelque chose a changé.
    fn publish(&self, session: &str, watch: &mut Watch, info: &Watched) {
        watch.refresh(info);
        let folder = self.folder(session);
        let folder = folder.as_ref().map(outside::startup);
        self.sessions.set_waiting(session, folder.or_else(|| watch.awaited(info)));
        if let Some(view) = &mut watch.view
            && view.main.thread.revision() != view.announced
        {
            view.announced = view.main.thread.revision();
            self.events.changed(Topic::Chat, Some(session.to_owned()));
        }
        let agents = watch.view.as_ref().map(|view| shown(view.main.thread.agents()));
        // Les hooks le disent même sans lecteur. Une session retrouvée n'a encore rien dit.
        let working = (watch.started || watch.view.is_some()).then_some(watch.busy);
        let working = info.doing.busy.filter(|_| info.visitor).or(working);
        self.sessions.set_work(session, working, watch.limited, agents.unwrap_or_default());
    }

    /// Ouvre le fil des sessions Claude Code dont un sous-agent travaille sans que personne ne lise :
    /// il se voit dans la barre latérale, même depuis le terminal.
    async fn notice_agents(self: &Arc<Self>) {
        for session in self.sessions.list() {
            let Some(info) = self.sessions.watched(&session.id) else { continue };
            if info.tool != Some(Tool::Claude) {
                continue;
            }
            // Personne n'a encore ouvert ce fil, et aucun hook ne l'annonce.
            if info.visitor {
                self.watch(&session.id);
            }
            if info.hub.is_none() || info.quit {
                continue;
            }
            let path = {
                let watch = self.watch(&session.id);
                let watch = lock(&watch);
                watch.journal_path(&info).filter(|_| watch.view.is_none())
            };
            if path.is_some_and(|path| Agents::stirring(&path, AGENT_STIRRING)) {
                // Fermée entre-temps, la session n'a plus rien à montrer.
                let _ = self.view(&session.id, |_| Ok(())).await;
            }
        }
    }

    /// Ouvre le fil au besoin et l'amène à jour avant de le montrer.
    async fn view<T: Send + 'static>(
        &self,
        id: &str,
        show: impl FnOnce(&mut View) -> ApiResult<T> + Send + 'static,
    ) -> ApiResult<T> {
        let info = self.conversation(id)?;
        let watch = self.watch(id);
        let opening = lock(&watch).view.is_none();
        // Un agent relancé n'a rien entendu : seul l'écran dit si l'outil travaille.
        let seen = if opening { screen(self.sessions.tmux(), id).await } else { None };
        // La première lecture d'une longue conversation ne doit pas retenir les tâches réseau.
        tokio::task::spawn_blocking(move || {
            let mut watch = lock(&watch);
            watch.follow(&info);
            let working = seen.map(|seen| seen.working && info.hub.is_some());
            let before = watch.busy;
            watch.open(&info);
            watch.refresh(&info);
            if let Some(working) = working {
                // Une conversation interrompue avant la fin de son tour n'est pas au travail.
                watch.busy = before || working;
                watch.working_seen |= working;
                watch.refresh(&info);
            }
            let view = watch.open(&info);
            view.read_at = Instant::now();
            show(view)
        })
        .await
        .map_err(|error| ApiError::internal("the conversation could not be read", error))?
    }

    /// À part de `run` : la première lecture d'une longue conversation ne doit pas retarder les autres.
    async fn run_agents(inner: Weak<Self>) {
        loop {
            tokio::time::sleep(AGENTS_EVERY).await;
            let Some(inner) = inner.upgrade() else { return };
            inner.notice_agents().await;
        }
    }

    /// À part aussi : approuver un dossier attend que l'écran se redessine.
    async fn run_folders(inner: Weak<Self>) {
        loop {
            tokio::time::sleep(FOLDERS_EVERY).await;
            let Some(inner) = inner.upgrade() else { return };
            inner.watch_folders().await;
        }
    }

    async fn run(inner: Weak<Self>) {
        for beat in 0_u32.. {
            tokio::time::sleep(TICK).await;
            let Some(inner) = inner.upgrade() else { return };
            if beat.is_multiple_of(SCREEN_EVERY * 2) {
                inner.follow_codex();
                inner.follow_outside().await;
            }
            let watches: Vec<_> = lock(&inner.watches)
                .iter()
                .map(|(id, watch)| (id.clone(), Arc::clone(watch)))
                .collect();
            for (id, watch) in watches {
                let Some(info) = inner.sessions.watched(&id) else {
                    lock(&watch).release(|_| true);
                    lock(&inner.watches).remove(&id);
                    continue;
                };
                if info.tool != Some(Tool::Claude) {
                    let mut watch = lock(&watch);
                    if watch.view.take().is_some() || !watch.pending.is_empty() {
                        watch.release(|_| true);
                    }
                    continue;
                }
                let looking = beat.is_multiple_of(SCREEN_EVERY) && {
                    let watch = lock(&watch);
                    let waiting = info.doing.waiting.is_some();
                    info.hub.is_some() && (watch.busy || !watch.pending.is_empty() || waiting)
                };
                let seen = if looking { look_at(inner.sessions.tmux(), &id).await } else { None };
                let mut watch = lock(&watch);
                watch.follow(&info);
                if let Some((seen, dialog)) = seen {
                    watch.look(seen);
                    watch.dialog = Some((info.doing.since_ms.unwrap_or(0), dialog));
                }
                let idle = watch.pending.is_empty()
                    && watch.view.as_ref().is_some_and(|view| {
                        let mut agents = view.main.thread.agents().iter();
                        view.read_at.elapsed() > FORGOTTEN
                            && !agents.any(|agent| agent.state == ToolState::Running)
                    });
                if idle {
                    watch.view = None;
                }
                inner.publish(&id, &mut watch, &info);
            }
        }
    }
}

impl Chats {
    #[must_use]
    pub fn start(
        paths: Paths,
        config: Arc<Config>,
        sessions: Arc<Sessions>,
        events: Events,
    ) -> Self {
        let points = Arc::new(points::Store::new(paths.clone(), Arc::clone(&sessions)));
        let inner = Arc::new(Inner {
            points,
            paths,
            sessions,
            events,
            config,
            watches: Mutex::default(),
            folders: Mutex::default(),
            sending: tokio::sync::Mutex::default(),
            commands: Mutex::default(),
        });
        tokio::spawn(Inner::run(Arc::downgrade(&inner)));
        tokio::spawn(Inner::run_agents(Arc::downgrade(&inner)));
        tokio::spawn(Inner::run_folders(Arc::downgrade(&inner)));
        Self(inner)
    }

    /// États des fichiers gardés avant chaque demande.
    #[must_use]
    pub fn points(&self) -> &Arc<points::Store> {
        &self.0.points
    }

    pub async fn read(&self, id: &str, position: &Position) -> ApiResult<Chat> {
        let position = Position { epoch: position.epoch.clone(), ..*position };
        let info = self.0.conversation(id)?;
        self.certain(id)?;
        let mut chat = match info.tool {
            Some(Tool::Codex) => self.0.codex(id, &info, |view| view.page(&position, &info)),
            Some(tool @ Tool::Assistant(_)) => {
                self.0.refresh_outside(id, tool, info, true).await?;
                let watch = self.0.watch(id);
                let watch = lock(&watch);
                watch.outside.as_ref().ok_or_else(unavailable)?.thread.page(&position)
            }
            _ => self.0.view(id, move |view| Ok(view.main.thread.page(&position))).await?,
        };
        if let Some(asked) = self.0.folder(id) {
            chat.state = ChatState::Starting;
            chat.requests.push(asked);
        }
        Ok(chat)
    }

    /// Entre deux conversations possibles, l'agent n'en montre aucune et n'écrit à aucune.
    fn certain(&self, id: &str) -> ApiResult<()> {
        let agent = self.0.sessions.get(id)?.agent;
        if agent.is_some_and(|agent| agent.chat == ChatAccess::Ambiguous) {
            return Err(ambiguous());
        }
        Ok(())
    }

    pub async fn read_agent(&self, id: &str, agent: &str, at: &Position) -> ApiResult<Chat> {
        let position = Position { epoch: at.epoch.clone(), ..*at };
        let info = self.0.conversation(id)?;
        if info.tool == Some(Tool::Codex) {
            let follower = self.0.codex(id, &info, |view| view.follower.clone());
            let follower = follower
                .ok_or_else(|| ApiError::not_found("agent_not_found", "unknown sub-agent"))?;
            return follower.0.read_agent(agent, &position).await;
        }
        let agent = agent.to_owned();
        self.0
            .view(id, move |view| {
                let state = view.main.thread.state();
                let listed = view.main.thread.page(&Position::default()).agents;
                let running =
                    listed.iter().any(|one| one.id == agent && one.state == ToolState::Running);
                let found = view.agents.0.get_mut(&agent);
                let found = found
                    .ok_or_else(|| ApiError::not_found("agent_not_found", "unknown sub-agent"))?;
                let thread = &mut found.journal.thread;
                thread.set_state(state);
                thread.set_busy(running);
                Ok(thread.page(&position))
            })
            .await
    }

    /// `images` : identifiants d'images déjà déposées pour cette session.
    pub async fn send(&self, id: &str, text: &str, images: &[String]) -> ApiResult<()> {
        let info = self.0.conversation(id)?;
        if info.hub.is_none() {
            return Err(interrupted());
        }
        if info.quit {
            return Err(quit());
        }
        self.certain(id)?;
        if self.0.folder(id).is_some() {
            return Err(pending_request());
        }
        let images = images::find(&self.0.paths, id, images)?;
        let alone = !images.is_empty() && text.trim().is_empty();
        let text = if alone { String::new() } else { pasteable(text)? };
        let _turn = self.0.sending.lock().await;
        if let Some(Tool::Assistant(_)) = info.tool {
            {
                let watch = self.0.watch(id);
                let watch = lock(&watch);
                let view = watch.outside.as_ref().ok_or_else(starting)?;
                // Même pas encore lisible à l'écran, une demande prendrait le message pour réponse.
                if view.shown.is_some() || view.since_ms.is_some() {
                    return Err(pending_request());
                }
                if view.thread.state() != ChatState::Ready {
                    return Err(starting());
                }
            }
            // Gemini se dit prêt même derrière un menu, qui prendrait le message.
            if !self.clear(id, info.tool).await {
                return Err(pending_request());
            }
            return self.paste_noting(id, &info, &text, &images).await;
        }
        if info.tool == Some(Tool::Codex) {
            let (follower, asked) = self.0.codex(id, &info, |view| {
                (view.follower.clone(), !lock(&view.thread).requests().is_empty())
            });
            if asked {
                return Err(pending_request());
            }
            // Lancé hors de Merja, il reçoit ce qui est tapé dans son terminal, et rien d'autre.
            if info.visitor {
                if info.conversation_id.is_none() {
                    return Err(starting());
                }
                // Hors de son service, ses demandes ne se voient qu'à l'écran.
                if !self.clear(id, info.tool).await {
                    return Err(pending_request());
                }
                return self.paste(id, &info, &text, &images).await;
            }
            let follower = follower.ok_or_else(starting)?;
            self.keep_point(id, &text).await;
            let effort = self.0.sessions.effort_next(id);
            let noted = self.reminded(id, &text, TOPIC_TOOL.now());
            return match follower.0.send(&noted, &images, effort.clone()).await? {
                (Outgoing::Turn, opened) => {
                    // Ajouté à un tour déjà commencé, il n'a rien changé : il repartira.
                    if let Some(effort) = effort.filter(|_| opened) {
                        self.0.sessions.effort_taken(id, &effort);
                    }
                    Ok(())
                }
                (Outgoing::Terminal, _) => self.paste(id, &info, &text, &images).await,
            };
        }
        let watch = self.0.watch(id);
        let not_started = {
            let mut watch = lock(&watch);
            watch.follow(&info);
            if !watch.pending.is_empty() || watch.awaited(&info).is_some() {
                return Err(pending_request());
            }
            if info.visitor && info.conversation_id.is_none() {
                return Err(starting());
            }
            info.hooks && !watch.started && !info.started && watch.journal_path(&info).is_none()
        };
        // Entrée approuverait le dossier à la place de l'utilisateur.
        if not_started {
            return Err(starting());
        }
        if !self.clear(id, info.tool).await {
            return Err(pending_request());
        }
        if !info.visitor {
            self.keep_point(id, &text).await;
        }
        self.paste(id, &info, &text, &images).await
    }

    /// Le message, suivi du rappel si un changement de sujet pourrait être proposé. Jamais une commande
    /// « / », une image seule ni un avis de Merja.
    fn reminded(&self, id: &str, text: &str, note: &str) -> String {
        let said = !text.is_empty() && !text.starts_with('/') && !team::is_notice(text);
        if said && self.0.sessions.wants_topic(id) {
            let noted = format!("{text}\n{note}");
            if noted.len() <= MESSAGE_LIMIT {
                return noted;
            }
        }
        text.to_owned()
    }

    /// Comme `paste`, avec les notes que Gemini et Vibe reçoivent à la place des consignes d'un serveur
    /// MCP : l'une au premier message, l'autre quand un changement de sujet pourrait être proposé. Une
    /// commande « / », une image seule ou un avis de Merja n'en portent pas.
    async fn paste_noting(
        &self,
        id: &str,
        info: &Watched,
        text: &str,
        images: &[String],
    ) -> ApiResult<()> {
        let said = !text.is_empty() && !text.starts_with('/');
        let first = said && self.0.sessions.wants_note(id);
        let mode = self.0.sessions.get(id)?.permission_mode;
        let mut noted = text.to_owned();
        if first {
            noted.push('\n');
            let note = if mode == Some(PermissionMode::Bypass) { FREE_NOTE } else { NOTE };
            noted.push_str(note.now());
        }
        if said {
            noted = self.reminded(id, &noted, TOPIC_NOTE.now());
        }
        let fits = noted.len() <= MESSAGE_LIMIT;
        self.paste(id, info, if fits { &noted } else { text }, images).await?;
        if first && fits {
            self.0.sessions.noted(id);
        }
        Ok(())
    }

    /// Rien à l'écran ne prendrait un message pour une réponse.
    async fn clear(&self, id: &str, tool: Option<Tool>) -> bool {
        self.0.capture(id).await.is_some_and(|screen| {
            // Une réponse de Claude Code peut commencer par une liste, avec la même puce qu'un curseur.
            let menu = tool != Some(Tool::Claude)
                && dialog::read(&screen)
                    .is_some_and(|dialog| dialog.choices.iter().any(|one| one.chosen));
            !menu && !dialog::waits(&screen)
        })
    }

    /// Écrit la première demande d'un outil dont Merja ne lit pas la conversation. Faux tant qu'il
    /// n'est pas prêt : il faut qu'il lise sa saisie, et que son écran se soit posé.
    pub async fn open_with(&self, id: &str, text: &str) -> ApiResult<bool> {
        let info = self.0.sessions.watched(id).ok_or_else(unknown)?;
        let Some(hub) = info.hub.clone() else { return Err(interrupted()) };
        if info.quit {
            return Err(quit());
        }
        let settled = async {
            let (at, before) = (hub.position(), self.0.capture(id).await);
            tokio::time::sleep(SETTLED).await;
            before.is_some() && hub.position() == at
        };
        if !hub.tracked().takes_paste() || !settled.await {
            return Ok(false);
        }
        // Une question de démarrage prendrait la demande pour une réponse.
        let shown = self.0.capture(id).await.unwrap_or_default();
        if dialog::read(&shown).is_some() || dialog::confirms(&shown) {
            return Ok(false);
        }
        let text = pasteable(text)?;
        let _turn = self.0.sending.lock().await;
        self.paste_noting(id, &info, &text, &[]).await.map(|()| true)
    }

    /// Joue une saisie dans l'ordre, comme au clavier.
    pub async fn type_in(&self, id: &str, steps: &[InputStep]) -> ApiResult<()> {
        let length: usize = steps
            .iter()
            .map(|step| if let InputStep::Text { text } = step { text.len() } else { 0 })
            .sum();
        if steps.is_empty() || steps.len() > MAX_STEPS || length > MESSAGE_LIMIT {
            return Err(ApiError::invalid("invalid_input", "the input is empty or too long"));
        }
        // Tout est vérifié avant la première touche.
        let keys = steps
            .iter()
            .map(|step| match step {
                InputStep::Text { .. } => Ok(None),
                InputStep::Key { key } => key_name(key).map(Some).ok_or_else(|| {
                    ApiError::invalid("invalid_input", format!("unknown key: {key}"))
                }),
            })
            .collect::<ApiResult<Vec<_>>>()?;
        self.0.sessions.hub(id)?;
        let _turn = self.0.sending.lock().await;
        for (index, (step, key)) in steps.iter().zip(keys).enumerate() {
            match (step, key) {
                (InputStep::Text { text }, _) => {
                    // Une séquence de contrôle fermerait le cadre du collage.
                    let text = typeable(text);
                    self.0.type_text(id, &text, text.contains('\n')).await?;
                }
                (InputStep::Key { .. }, Some(key)) => self.0.press(id, &key).await?,
                (InputStep::Key { .. }, None) => {}
            }
            if let Some(next) = steps.get(index + 1) {
                let pasted = matches!(step, InputStep::Text { .. });
                let escaped = matches!(step, InputStep::Key { key } if key == "Escape");
                let keyed = matches!(next, InputStep::Key { .. });
                // Un outil doit avoir pris le collage ; et ce qui suit Échap serait lu avec lui.
                let pause = if (pasted && keyed) || escaped { PASTE_PAUSE } else { KEY_PAUSE };
                tokio::time::sleep(pause).await;
            }
        }
        Ok(())
    }

    /// L'état des fichiers juste avant que la demande parte, sans la retenir s'il tarde ou échoue.
    async fn keep_point(&self, id: &str, text: &str) {
        self.0.points.before(id, Some(text), points::BEFORE_SEND).await;
        self.0.points.sending(id, text);
    }

    /// Saisit le texte dans le terminal, comme un collage suivi d'Entrée. L'outil joint une image
    /// quand son chemin arrive seul dans un collage ; après le texte, qui peut commencer par « / ».
    async fn paste(
        &self,
        id: &str,
        info: &Watched,
        text: &str,
        images: &[String],
    ) -> ApiResult<()> {
        if info.hub.as_ref().is_none_or(|hub| hub.ended().is_some()) {
            return Err(interrupted());
        }
        // Dans un shell, le message serait exécuté comme une commande.
        let held = async || {
            if self.0.sessions.holds_terminal(id).await { Ok(()) } else { Err(quit()) }
        };
        held().await?;
        for part in std::iter::once(text).chain(images.iter().map(String::as_str)) {
            if part.is_empty() {
                continue;
            }
            self.0.type_text(id, part, true).await?;
            tokio::time::sleep(PASTE_PAUSE).await;
            held().await?;
        }
        // Sans hook ni service, une autorisation a pu s'afficher entre-temps : Entrée l'accorderait.
        let alone = info.visitor || matches!(info.tool, Some(Tool::Assistant(_)));
        if alone && !dialog::waits(text) {
            let screen = self.0.capture(id).await;
            if screen.is_none_or(|screen| dialog::waits(&screen)) {
                return Err(ApiError::conflict(
                    "message_left",
                    "a request appeared: the message is still in the terminal, not sent",
                ));
            }
        }
        self.0.press(id, "Enter").await
    }

    pub async fn interrupt(&self, id: &str) -> ApiResult<()> {
        let info = self.0.conversation(id)?;
        if info.quit {
            return Err(quit());
        }
        if info.hub.is_none() {
            return Err(interrupted());
        }
        self.certain(id)?;
        if info.tool == Some(Tool::Codex) {
            let follower = self.0.codex(id, &info, |view| view.follower.clone());
            return follower.ok_or_else(starting)?.0.interrupt().await;
        }
        if let Some(Tool::Assistant(_)) = info.tool {
            let watch = self.0.watch(id);
            let busy = lock(&watch).outside.as_ref().is_some_and(|view| view.thread.busy());
            if busy && self.0.sessions.holds_terminal(id).await {
                self.0.press(id, "Escape").await?;
            }
            return Ok(());
        }
        if info.visitor && !self.0.sessions.holds_terminal(id).await {
            return Err(quit());
        }
        let server = self.0.sessions.tmux();
        let seen = screen(server, id).await.unwrap_or_default();
        let watch = self.0.watch(id);
        let busy = {
            let watch = lock(&watch);
            watch.busy || !watch.pending.is_empty()
        };
        // Au repos, deux Échap ouvriraient le retour en arrière.
        if let Some(server) = server.filter(|_| busy || seen.working || seen.dialog) {
            tmux(server, &["send-keys", "-t", &format!("={id}:"), "Escape"])
                .await
                .ok_or_else(|| ApiError::internal("the tool could not be stopped", "tmux"))?;
        }
        Ok(())
    }

    /// Rend le message qui accompagnait un refus s'il n'a pas pu partir : une autre demande attend.
    pub async fn reply(
        &self,
        id: &str,
        request: &str,
        reply: ChatReply,
    ) -> ApiResult<Option<String>> {
        let info = self.0.conversation(id)?;
        if self.0.folder(id).is_some_and(|asked| asked.id == request) {
            return self.0.reply_folder(id, &info, reply).await.map(|()| None);
        }
        if info.tool == Some(Tool::Codex) {
            if info.quit {
                return Err(closed());
            }
            let follower = self.0.codex(id, &info, |view| view.follower.clone());
            return follower.ok_or_else(closed)?.0.reply(request, reply).await.map(|()| None);
        }
        let shown = {
            let watch = self.0.watch(id);
            let watch = lock(&watch);
            let outside = watch.outside.as_ref().and_then(|view| view.shown.clone());
            outside.or_else(|| watch.visitor_shown.clone())
        };
        if let Some(shown) = shown.filter(|shown| shown.request.id == request) {
            let message = self.0.answer(id, &shown, reply).await?;
            self.0.replied(id, request);
            if let Some(message) = message {
                // Le refus arrête le tour : ce qui l'accompagne est la demande suivante.
                tokio::time::sleep(SETTLED).await;
                let text = pasteable(&message)?;
                let _turn = self.0.sending.lock().await;
                if !self.clear(id, info.tool).await {
                    return Ok(Some(message));
                }
                self.paste(id, &info, &text, &[]).await?;
            }
            return Ok(None);
        }
        let watch = self.0.watch(id);
        let mut watch = lock(&watch);
        watch.follow(&info);
        watch.refresh(&info);
        let index = watch.pending.iter().position(|pending| pending.request.id == request);
        let index = index.ok_or_else(closed)?;
        let pending = &watch.pending[index];
        let decision = pending.asked.decide(&pending.request.content, reply)?;
        let sent = watch.pending.remove(index).answer.send(Some(decision));
        watch.settled = Some(Instant::now());
        self.0.publish(id, &mut watch, &info);
        sent.map(|()| None).map_err(|_| closed())
    }

    /// Le service de Codex tient-il cette conversation ? Sans lui, rien ne peut lui être réglé.
    pub(crate) async fn codex_serves(&self, id: &str) -> ApiResult<()> {
        let info = self.0.conversation(id)?;
        let follower = self.0.codex(id, &info, |view| view.follower.clone());
        follower.ok_or_else(starting)?.0.serves().await
    }

    pub async fn commands(&self, id: &str) -> ApiResult<Vec<ChatCommand>> {
        let info = self.0.conversation(id)?;
        if let Some(Tool::Assistant(_)) = info.tool {
            return Ok(Vec::new());
        }
        if info.tool == Some(Tool::Codex) {
            let follower = self.0.codex(id, &info, |view| view.follower.clone());
            return match follower {
                Some(follower) => follower.0.commands().await,
                None => Ok(Vec::new()),
            };
        }
        let Some(config_dir) = info.config_dir else { return Ok(Vec::new()) };
        let key = (config_dir.clone(), info.cwd.clone());
        if let Some((at, commands)) = lock(&self.0.commands).get(&key)
            && at.elapsed() < COMMANDS_KEPT
        {
            return Ok(commands.clone());
        }
        let Some(program) = tools::find(ToolId::Claude, &self.0.paths.home) else {
            return Ok(Vec::new());
        };
        let environment = (config_dir != self.0.paths.home.join(".claude"))
            .then(|| ("CLAUDE_CONFIG_DIR".to_owned(), config_dir.to_string_lossy().into_owned()));
        let listed = claude::commands::list(&program.path, &info.cwd, environment).await;
        let Some(commands) = listed else { return Ok(Vec::new()) };
        lock(&self.0.commands).insert(key, (Instant::now(), commands.clone()));
        Ok(commands)
    }

    /// Ce que `merja-agent hook` rapporte. Pour une demande, ne revient qu'avec la décision ; `None`
    /// laisse le terminal décider.
    pub async fn hook(&self, call: HookCall) -> Option<Value> {
        let HookCall { session, id, retry, input } = call;
        let info = self.0.conversation(&session).ok();
        let info =
            info.filter(|info| info.tool == Some(Tool::Claude) && info.hooks && !info.visitor)?;
        let event = input["hook_event_name"].as_str()?;
        let agent = input["agent_id"].as_str().map(str::to_owned);
        // Tapée au terminal : l'outil attend la réponse de son hook avant de se mettre au travail.
        if event == "UserPromptSubmit" && agent.is_none() {
            let prompt = input["prompt"].as_str();
            if !self.0.points.heard(&session, prompt) {
                self.0.points.before(&session, prompt, points::BEFORE_HOOK).await;
            }
        }
        let watch = self.0.watch(&session);
        let waiting = {
            let mut watch = lock(&watch);
            watch.follow(&info);
            if agent.is_none()
                && let Some(path) = input["transcript_path"].as_str()
            {
                watch.transcript = Some(path.into());
            }
            if !watch.started {
                watch.started = true;
                self.0.sessions.mark_started(&session);
            }
            let main = |pending: &Pending| pending.request.agent_id.is_none();
            let waiting = match event {
                // Après un compactage, le tour continue.
                "SessionStart" if input["source"] != "compact" => {
                    watch.release(|_| true);
                    watch.live.clear();
                    (watch.busy, watch.limited) = (false, false);
                    None
                }
                "UserPromptSubmit" if agent.is_none() => {
                    watch.release(main);
                    (watch.busy, watch.limited) = (true, false);
                    None
                }
                "Stop" | "StopFailure" if agent.is_none() => {
                    watch.limited = event == "StopFailure" && input["error"] == "rate_limit";
                    // La dernière réponse doit être lue avant d'effacer le texte provisoire.
                    watch.refresh(&info);
                    watch.release(main);
                    watch.busy = false;
                    None
                }
                "MessageDisplay" if agent.is_none() => {
                    show(&mut watch, &input);
                    None
                }
                hook::PERMISSION => {
                    let asked = Asked::read(&input)?;
                    let (answer, receiver) = oneshot::channel();
                    let request = ChatRequest {
                        id: id.clone(),
                        at_ms: now_ms(),
                        agent_id: agent.clone(),
                        content: asked.content(&info.cwd),
                        terminal: false,
                    };
                    watch.pending.retain(|pending| pending.request.id != id);
                    watch.open(&info);
                    watch.pending.push(Pending {
                        request,
                        asked,
                        call: None,
                        seen: false,
                        missed: 0,
                        retry,
                        answer,
                    });
                    watch.busy = true;
                    Some(receiver)
                }
                _ => None,
            };
            if watch.view.is_some() {
                self.0.publish(&session, &mut watch, &info);
            } else {
                // Fil oublié : l'app, si elle l'affiche encore, doit le relire.
                self.0.events.changed(Topic::Chat, Some(session.clone()));
            }
            waiting
        };
        let mut waiting = Waiting { inner: Arc::clone(&self.0), session, answer: Some(waiting?) };
        waiting.answer.as_mut()?.await.ok()?
    }
}

/// Touche nommée, dans les mots de tmux, qui l'envoie comme le programme l'attend.
fn key_name(key: &str) -> Option<String> {
    let known = match key {
        "Enter" | "Escape" | "Tab" | "Up" | "Down" | "Left" | "Right" | "Home" | "End"
        | "Space" => key,
        "Shift-Tab" => "BTab",
        "Backspace" => "BSpace",
        "Delete" => "DC",
        "PageUp" => "PPage",
        "PageDown" => "NPage",
        _ => {
            let letter = key.strip_prefix("Ctrl-")?;
            let plain = letter.len() == 1 && letter.bytes().all(|byte| byte.is_ascii_alphabetic());
            return plain.then(|| format!("C-{}", letter.to_ascii_lowercase()));
        }
    };
    Some(known.to_owned())
}

/// Ajoute les lignes affichées à la réponse en cours.
fn show(watch: &mut Watch, input: &Value) {
    let (Some(message), Some(index), Some(delta)) =
        (input["message_id"].as_str(), input["index"].as_u64(), input["delta"].as_str())
    else {
        return;
    };
    if !watch.live.iter().any(|live| live.message == message) {
        watch.live.push(Live { message: message.to_owned(), ..Live::default() });
    }
    let done = input["final"] == true;
    if let Some(live) = watch.live.iter_mut().find(|live| live.message == message) {
        live.parts.insert(index, delta.to_owned());
        live.done |= done;
    }
    watch.busy |= !done;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_dialog_only_counts_for_the_wait_it_was_read_in() {
        let old = dialog::read("Ready to submit your answers?\n\n❯ 1. Submit answers\n  2. Cancel");
        assert!(old.is_some());
        let mut watch = Watch { dialog: Some((1, old.clone())), ..Watch::default() };
        assert_eq!(watch.looked(1).map(Option::is_some), Some(true));
        assert!(watch.looked(2).is_none());
        // Regardé pendant cette attente, sans rien y trouver : ce n'est pas « pas encore regardé ».
        watch.dialog = Some((2, None));
        assert_eq!(watch.looked(2).map(Option::is_some), Some(false));
    }
}
