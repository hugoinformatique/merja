//! Reprise : le point d'une conversation, pour la continuer dans une autre session. L'outil l'écrit
//! s'il peut répondre ; sinon Merja la tire de la conversation, sans IA.
//!
//! À ne pas confondre avec `handover`, qui recopie un journal vers un autre compte du même outil :
//! ici c'est du texte, qui vaut pour n'importe quel outil.

use std::collections::{BTreeMap, HashMap};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError, Weak};
use std::time::Duration;

use merja_protocol::chat::{ChatContent, ChatItem, NoticeKind, ToolAction, ToolState};
use merja_protocol::queue::QueueHold;
use merja_protocol::recap::{Recap, RecapSource, RecapState};
use merja_protocol::sessions::{Session, SessionState};
use merja_protocol::system::Topic;
use serde::{Deserialize, Serialize};

use crate::app::App;
use crate::chat::Position;
use crate::error::{ApiError, ApiResult};
use crate::events::Events;
use crate::git;
use crate::language::Said;
use crate::paths::Paths;
use crate::present::Tool;
use crate::sessions::Sessions;
use crate::team;
use crate::util::{create_private_dir, now_ms, read_json, write_json};

/// Première ligne d'une reprise, à relire avec le reste : sans elle, l'outil qui la reçoit commente
/// le texte au lieu de se mettre au travail.
const BY_AGENT: Said = Said {
    fr: "Reprends ce travail, commencé dans une autre conversation, à partir de « Reste à faire ».",
    en: "Resume this work, started in another conversation, from “Remaining”.",
};
const BY_MERJA: Said = Said {
    fr: "Reprends ce travail, commencé dans une autre conversation. Vérifie d'abord où il en est dans le dossier.",
    en: "Resume this work, started in another conversation. First check where it stands in the folder.",
};
/// Début de la demande, qui la fait retrouver dans le fil.
pub(crate) const MARK: Said = Said {
    fr: "Merja : écris la reprise de cette conversation",
    en: "Merja: write the recap of this conversation",
};
const REQUEST: Said = Said {
    fr: "Merja : écris la reprise de cette conversation, pour quelqu'un qui ne l'a pas lue. \
Rubriques, en omettant les vides : But, Décisions, Fait, Reste à faire, Fichiers, Pièges, Contrôles. \
600 mots au plus. Ni secret, ni jeton, ni mot de passe. N'utilise aucun outil et ne modifie rien. \
Réponds par la reprise seule.",
    en: "Merja: write the recap of this conversation, for someone who has not read it. \
Sections, leaving out empty ones: Goal, Decisions, Done, Remaining, Files, Pitfalls, Checks. \
600 words at most. No secret, token or password. Use no tool and change nothing. \
Reply with the recap only.",
};
const TICK: Duration = Duration::from_millis(500);
/// Temps laissé à l'outil, compté à partir de l'envoi et non de la mise en file.
const LIMIT_MS: i64 = 3 * 60_000;
/// Heure d'envoi d'une demande partie avant un redémarrage de l'agent.
const LOST: i64 = 0;
/// Écart toléré entre l'heure de la mise en file et celle que note le journal.
const SKEW_MS: i64 = 2_000;
pub(crate) const MAX_TEXT: usize = 20_000;
const MAX_ASKED: usize = 2_000;
const MAX_ANSWER: usize = 8_000;
const LAST_ASKED: usize = 3;
const MAX_FILES: usize = 50;
/// Pages du fil relues en arrière, au plus.
const MAX_PAGES: usize = 50;

#[derive(Debug, Clone, Serialize, Deserialize)]
struct Stored {
    recap: Recap,
    /// La demande dans la file.
    item: Option<String>,
    asked_ms: i64,
    /// Constaté hors de la file.
    sent_ms: Option<i64>,
}

#[derive(Debug)]
pub struct Recaps {
    paths: Paths,
    events: Events,
    list: Mutex<BTreeMap<String, Stored>>,
}

fn file(paths: &Paths) -> PathBuf {
    paths.state().join("recaps.json")
}

/// Ni caractère de contrôle, sauf saut de ligne et tabulation, ni plus de `limit` caractères.
pub(crate) fn plain(text: &str, limit: usize) -> String {
    let kept = text.chars().filter(|c| !c.is_control() || matches!(c, '\n' | '\t'));
    kept.take(limit).collect::<String>().trim().to_owned()
}

/// Le fil, en remontant assez loin pour avoir son début. Rend aussi l'outil au travail ou non.
pub(crate) async fn history(app: &App, id: &str) -> ApiResult<(Vec<ChatItem>, bool)> {
    let chat = app.chats.read(id, &Position::default()).await?;
    let (mut items, mut earlier, busy) = (chat.items, chat.has_earlier, chat.busy);
    for _ in 0..MAX_PAGES {
        let Some(first) = items.first().filter(|_| earlier).map(|item| item.order) else { break };
        let at = Position { epoch: Some(chat.epoch.clone()), since: None, before: Some(first) };
        let page = app.chats.read(id, &at).await?;
        earlier = page.has_earlier;
        items.splice(0..0, page.items);
    }
    Ok((items, busy))
}

/// Ce que le fil dit de la demande de reprise. `None` : elle n'y est pas encore.
#[derive(Debug, PartialEq, Eq)]
struct Answer {
    text: Option<String>,
    /// Un autre message a suivi : rien de plus ne viendra pour celle-ci.
    closed: bool,
    /// Arrêtée par l'utilisateur.
    stopped: bool,
}

fn answer_in(items: &[ChatItem], asked_ms: i64) -> Option<Answer> {
    let asked = items.iter().rposition(|item| {
        matches!(&item.content, ChatContent::User { text, .. } if MARK.all().iter().any(|mark| text.contains(mark)))
            && item.at_ms.is_none_or(|at| at >= asked_ms - SKEW_MS)
    })?;
    let mut said: Vec<&str> = Vec::new();
    let (mut closed, mut stopped) = (false, false);
    for item in &items[asked + 1..] {
        match &item.content {
            // Ce qui suit répond à ce message-là, pas à la demande de reprise.
            ChatContent::User { .. } => {
                closed = true;
                break;
            }
            ChatContent::Assistant { text, streaming: false } => said.push(text),
            ChatContent::Notice { kind: NoticeKind::Interrupted, .. } => stopped = true,
            _ => {}
        }
    }
    let text = Some(plain(&said.join("\n\n"), MAX_TEXT)).filter(|text| !text.is_empty());
    Some(Answer { text, closed, stopped })
}

/// Ce qu'il reste à faire d'une demande partie.
#[derive(Debug, PartialEq, Eq)]
enum Verdict {
    Wait,
    Ready(String),
    /// Rien d'exploitable : Merja l'écrit elle-même.
    Fallback,
}

fn judge(answer: Option<Answer>, busy: bool, rested: bool, late: bool) -> Verdict {
    let Some(Answer { text, closed, stopped }) = answer else {
        return if late { Verdict::Fallback } else { Verdict::Wait };
    };
    if stopped {
        return Verdict::Fallback;
    }
    match text {
        Some(text) if closed || (!busy && (rested || late)) => Verdict::Ready(text),
        _ if closed || late => Verdict::Fallback,
        _ => Verdict::Wait,
    }
}

/// Parties de la reprise écrite sans IA. Une partie inconnue est absente.
#[derive(Default)]
struct Parts {
    first: Option<String>,
    last: Vec<String>,
    answer: Option<String>,
    files: Vec<String>,
    folder: String,
    branch: Option<String>,
}

impl Parts {
    /// Les demandes de l'utilisateur et la dernière réponse : rien de ce que Merja a écrit.
    fn read(items: &[ChatItem]) -> Self {
        let (mut asked, mut files, mut answer) = (Vec::new(), Vec::new(), Vec::new());
        let (mut ours, mut said) = (false, Vec::new());
        for item in items {
            match &item.content {
                ChatContent::User { text, .. } => {
                    if !said.is_empty() {
                        answer = std::mem::take(&mut said);
                    }
                    ours = team::is_notice(text);
                    if !ours && !text.trim().is_empty() {
                        asked.push(plain(text, MAX_ASKED));
                    }
                }
                // La réponse à une demande de reprise n'est pas le travail.
                ChatContent::Assistant { text, streaming: false } if !ours => {
                    said.push(text.as_str())
                }
                ChatContent::Tool(tool)
                    if tool.action == ToolAction::Edit && tool.state == ToolState::Done =>
                {
                    files.extend(tool.files.iter().map(|file| file.path.clone()));
                }
                _ => {}
            }
        }
        if !said.is_empty() {
            answer = said;
        }
        let first = (!asked.is_empty()).then(|| asked.remove(0));
        let last = asked.split_off(asked.len().saturating_sub(LAST_ASKED));
        let answer = Some(plain(&answer.join("\n\n"), MAX_ANSWER)).filter(|text| !text.is_empty());
        Self { first, last, answer, files, ..Self::default() }
    }

    fn text(mut self) -> String {
        let mut seen = std::collections::HashSet::new();
        self.files.retain(|path| seen.insert(path.clone()));
        self.files.truncate(MAX_FILES);
        let mut parts = Vec::new();
        let mut part = |title: &str, body: String| {
            if !body.is_empty() {
                parts.push(format!("## {title}\n{body}"));
            }
        };
        let list = |lines: &[String]| {
            lines.iter().map(|line| format!("- {line}")).collect::<Vec<_>>().join("\n")
        };
        part(
            Said { fr: "Première demande", en: "First request" }.now(),
            self.first.unwrap_or_default(),
        );
        part(Said { fr: "Dernières demandes", en: "Latest requests" }.now(), list(&self.last));
        part(
            Said { fr: "Dernière réponse", en: "Last reply" }.now(),
            self.answer.unwrap_or_default(),
        );
        part(Said { fr: "Fichiers modifiés", en: "Changed files" }.now(), list(&self.files));
        part(Said { fr: "Dossier", en: "Folder" }.now(), self.folder);
        part(Said { fr: "Branche", en: "Branch" }.now(), self.branch.unwrap_or_default());
        plain(&format!("{}\n\n{}", BY_MERJA.now(), parts.join("\n\n")), MAX_TEXT)
    }
}

/// La reprise de Merja : la conversation, et ce que Git dit du dossier.
async fn written(app: &App, session: &Session) -> ApiResult<String> {
    let (items, _) = history(app, &session.id).await?;
    let mut parts = Parts::read(&items);
    let folder = Path::new(&session.cwd);
    session.cwd.clone_into(&mut parts.folder);
    if let Some(top) = git::top(folder) {
        parts.branch = git::branch_at(top);
        if let Ok(changes) = git::review::changes(top).await {
            let shown = changes.files.into_iter().map(|unsaved| {
                let path = top.join(&unsaved.file.path);
                let own = path.strip_prefix(folder).map(Path::to_path_buf);
                own.unwrap_or(path).to_string_lossy().into_owned()
            });
            parts.files.splice(0..0, shown);
        }
    }
    Ok(parts.text())
}

/// L'outil est-il en état de répondre à une demande ?
fn can_answer(app: &App, session: &Session) -> bool {
    let quit = app.sessions.watched(&session.id).is_none_or(|info| info.quit);
    session.state == SessionState::Running && !quit && !session.limited
}

impl Recaps {
    pub fn load(paths: &Paths, events: Events) -> std::io::Result<Self> {
        let list = read_json(&file(paths))?.unwrap_or_default();
        Ok(Self { paths: paths.clone(), events, list: Mutex::new(list) })
    }

    fn lock(&self) -> MutexGuard<'_, BTreeMap<String, Stored>> {
        self.list.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn save(&self, list: &BTreeMap<String, Stored>) {
        let written = create_private_dir(&self.paths.state())
            .and_then(|()| write_json(&file(&self.paths), list));
        if let Err(error) = written {
            tracing::error!(%error, "recaps not saved");
        }
    }

    fn announce(&self, sessions: &Sessions, id: &str) {
        let held = self
            .lock()
            .get(id)
            .is_some_and(|one| matches!(one.recap.state, RecapState::Writing | RecapState::Ready));
        sessions.set_recap(id, held);
        // Les apps ne relisent qu'à l'événement de la session.
        sessions.announce(id);
        self.events.changed(Topic::Chat, Some(id.to_owned()));
    }

    /// Au démarrage de l'agent. Une demande déjà partie n'est plus suivie : Merja écrit la reprise.
    pub fn restore(&self, app: &App) {
        let ids: Vec<String> = self.lock().keys().cloned().collect();
        {
            let mut list = self.lock();
            for (id, one) in list.iter_mut() {
                let waiting = one.item.as_deref().is_some_and(|item| app.queue.holds(id, item));
                if one.recap.state == RecapState::Writing && !waiting {
                    one.sent_ms = Some(LOST);
                }
            }
        }
        for id in ids {
            self.announce(&app.sessions, &id);
        }
    }

    #[must_use]
    pub fn read(&self, id: &str) -> Recap {
        self.lock().get(id).map(|one| one.recap.clone()).unwrap_or_default()
    }

    fn put(&self, app: &App, id: &str, stored: Stored) -> Recap {
        let recap = stored.recap.clone();
        {
            let mut list = self.lock();
            list.insert(id.to_owned(), stored);
            self.save(&list);
        }
        self.announce(&app.sessions, id);
        recap
    }

    pub async fn ask(&self, app: &App, id: &str, source: Option<RecapSource>) -> ApiResult<Recap> {
        let session = app.sessions.get(id)?;
        let tool = app.sessions.watched(id).and_then(|info| info.tool);
        let unavailable =
            || ApiError::conflict("recap_unavailable", "this session has no conversation");
        if !tool.is_some_and(Tool::has_journal) {
            return Err(unavailable());
        }
        let writing = |recap: &Recap| recap.state == RecapState::Writing;
        if writing(&self.read(id)) {
            return Ok(self.read(id));
        }
        let (items, _) = history(app, id).await.map_err(|_| unavailable())?;
        let said = items.iter().any(|item| {
            matches!(item.content, ChatContent::User { .. } | ChatContent::Assistant { .. })
        });
        if !said {
            return Err(ApiError::conflict("recap_empty", "nothing has been said yet"));
        }
        if source != Some(RecapSource::Merja) && can_answer(app, &session) {
            // Sous le verrou : deux demandes à la fois n'en font partir qu'une.
            let asked = {
                let mut list = self.lock();
                if let Some(one) = list.get(id).filter(|one| writing(&one.recap)) {
                    return Ok(one.recap.clone());
                }
                let asked_ms = now_ms();
                app.queue.ask_recap(app, id, REQUEST.now()).ok().map(|item| {
                    let recap = Recap {
                        state: RecapState::Writing,
                        source: Some(RecapSource::Agent),
                        text: None,
                        created_at_ms: Some(asked_ms),
                    };
                    let stored = Stored { recap, item: Some(item), asked_ms, sent_ms: None };
                    list.insert(id.to_owned(), stored.clone());
                    self.save(&list);
                    stored.recap
                })
            };
            if let Some(recap) = asked {
                self.announce(&app.sessions, id);
                return Ok(recap);
            }
        }
        let stored = Stored {
            recap: self.by_merja(app, &session).await,
            item: None,
            asked_ms: now_ms(),
            sent_ms: None,
        };
        Ok(self.put(app, id, stored))
    }

    async fn by_merja(&self, app: &App, session: &Session) -> Recap {
        let text = written(app, session).await.ok().filter(|text| !text.is_empty());
        Recap {
            state: if text.is_some() { RecapState::Ready } else { RecapState::Failed },
            source: Some(RecapSource::Merja),
            text,
            created_at_ms: Some(now_ms()),
        }
    }

    /// Retire la demande de la file, si elle n'est pas partie.
    fn withdraw(app: &App, id: &str, item: Option<&str>) {
        if let Some(item) = item {
            let _ = app.queue.remove(&app.sessions, id, item);
        }
    }

    /// La reprise écrite par Merja remplace celle qu'on attendait de l'outil, sauf si elle a été
    /// effacée entre-temps.
    async fn fall_back(&self, app: &App, session: &Session, asked_ms: i64) {
        let id = &session.id;
        let recap = self.by_merja(app, session).await;
        {
            let mut list = self.lock();
            let still =
                |one: &Stored| one.asked_ms == asked_ms && one.recap.state == RecapState::Writing;
            let Some(one) = list.get_mut(id).filter(|one| still(one)) else { return };
            Self::withdraw(app, id, one.item.take().as_deref());
            one.recap = recap;
            self.save(&list);
        }
        self.announce(&app.sessions, id);
    }

    /// La demande de reprise `item` vient d'être retirée de la file : la reprise est annulée.
    pub fn withdrawn(&self, app: &App, id: &str, item: &str) {
        let own = self.lock().get(id).is_some_and(|one| one.item.as_deref() == Some(item));
        if own {
            self.forget(app, id);
        }
    }

    /// Oublie la reprise : effacée, utilisée, ou session fermée.
    pub fn forget(&self, app: &App, id: &str) {
        {
            let mut list = self.lock();
            let Some(one) = list.remove(id) else { return };
            Self::withdraw(app, id, one.item.as_deref());
            self.save(&list);
        }
        self.announce(&app.sessions, id);
    }

    /// Note que la demande a quitté la file.
    fn sent(&self, id: &str, now: i64) -> i64 {
        let mut list = self.lock();
        let Some(one) = list.get_mut(id) else { return now };
        if let Some(at) = one.sent_ms {
            return at;
        }
        one.sent_ms = Some(now);
        self.save(&list);
        now
    }

    async fn look(&self, app: &App, id: &str, stored: Stored, resting: &mut HashMap<String, i64>) {
        let Ok(session) = app.sessions.get(id) else { return self.forget(app, id) };
        if stored.sent_ms == Some(LOST) || !can_answer(app, &session) {
            return self.fall_back(app, &session, stored.asked_ms).await;
        }
        if let Some(item) = stored.item.as_deref().filter(|item| app.queue.holds(id, item)) {
            // Retenue pour une raison qui ne passera pas d'elle-même.
            let held = app.queue.read(id).hold;
            if matches!(held, Some(QueueHold::Limit | QueueHold::Closed | QueueHold::Failed)) {
                tracing::debug!(session = id, item, "recap request held");
                self.fall_back(app, &session, stored.asked_ms).await;
            }
            return;
        }
        let now = now_ms();
        let late = now - self.sent(id, now) >= LIMIT_MS;
        // La fin du fil suffit : la réponse suit la demande. Relire toute une longue conversation deux
        // fois par seconde coûterait cher au serveur.
        let Ok(chat) = app.chats.read(id, &Position::default()).await else {
            if late {
                self.fall_back(app, &session, stored.asked_ms).await;
            }
            return;
        };
        // Une attente, un message en file ou un sous-agent resté en fond ne disent rien de ce tour.
        let turn = Session { waits: 0, queued: 0, agents: Vec::new(), ..session.clone() };
        let rested = match team::rest(&turn, turn.tool_left) {
            Some(rest) => now - *resting.entry(id.to_owned()).or_insert(now) >= rest,
            None => {
                resting.remove(id);
                false
            }
        };
        match judge(answer_in(&chat.items, stored.asked_ms), chat.busy, rested, late) {
            Verdict::Wait => {}
            Verdict::Fallback => self.fall_back(app, &session, stored.asked_ms).await,
            Verdict::Ready(text) => {
                {
                    let mut list = self.lock();
                    let Some(one) = list.get_mut(id).filter(|one| one.asked_ms == stored.asked_ms)
                    else {
                        return;
                    };
                    one.recap.state = RecapState::Ready;
                    one.recap.text = Some(format!("{}\n\n{text}", BY_AGENT.now()));
                    one.recap.created_at_ms = Some(now);
                    self.save(&list);
                }
                self.announce(&app.sessions, id);
            }
        }
    }
}

/// Suit les reprises en cours d'écriture, et oublie celles des sessions fermées.
pub async fn watch(app: Weak<App>) {
    let mut resting = HashMap::new();
    loop {
        tokio::time::sleep(TICK).await;
        let Some(app) = app.upgrade() else { return };
        let app: Arc<App> = app;
        let list = app.recaps.lock().clone();
        resting.retain(|id, _| list.contains_key(id));
        for (id, stored) in list {
            if app.sessions.get(&id).is_err() {
                app.recaps.forget(&app, &id);
            } else if stored.recap.state == RecapState::Writing {
                app.recaps.look(&app, &id, stored, &mut resting).await;
            }
        }
    }
}

#[cfg(test)]
mod tests;
