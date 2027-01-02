//! Changement de sujet : l'outil signale une demande sans rapport, Merja décide s'il faut en parler,
//! et l'utilisateur choisit. Le titre et la demande sont écrits par une IA : ils sont montrés, jamais
//! interprétés.

use std::collections::{BTreeMap, HashSet};
use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError, Weak};
use std::time::Duration;

use merja_protocol::chat::{ChatContent, ChatItem};
use merja_protocol::sessions::{CreateSession, Session, SessionKind};
use merja_protocol::system;
use merja_protocol::topic::{SessionTopic, TopicAction, TopicOutcome, TopicState};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::app::App;
use crate::chat::pasteable;
use crate::effort;
use crate::error::{ApiError, ApiResult};
use crate::events::Events;
use crate::language::Said;
use crate::paths::Paths;
use crate::present::Tool;
use crate::recap;
use crate::say;
use crate::sessions::Sessions;
use crate::team;
use crate::util::{create_private_dir, now_ms, read_json, write_json};
use crate::waits;

const TICK: Duration = Duration::from_millis(500);
/// Sous ce contexte, une session neuve n'économise rien : elle doit tout redécouvrir. **Mesuré** avec
/// Codex, même demande : à égalité vers 60 000 tokens, nettement moins chère à 100 000.
const MIN_CONTEXT: u64 = 100_000;
/// Et il doit avoir doublé depuis la première réponse, dont le poids se paie de toute façon.
const GROWTH: u64 = 2;
/// Faute de mesure, la longueur de la conversation se compte en demandes.
const MIN_REQUESTS: usize = 6;
/// Après « Continuer ici », le sujet fait partie de la conversation : rien n'est proposé pendant
/// autant de demandes, même sous un autre titre. **Constaté** : sinon la suite de ce même sujet l'est.
const SETTLED: usize = 6;
/// Après deux refus, la question n'est plus posée dans cette session.
const MAX_REFUSALS: usize = 2;
const TITLE_LIMIT: usize = 80;
const REQUEST_LIMIT: usize = 8_000;

pub(crate) const NO: Said =
    Said { fr: "Continue ici, sans en parler.", en: "Carry on here, without mentioning it." };
pub(crate) const SHOWN: Said = Said {
    fr: "L'utilisateur choisit dans Merja. Termine ton tour sans traiter cette demande.",
    en: "The user is choosing in Merja. End your turn without handling this request.",
};

/// Ce que Merja sait de la session quand un sujet est signalé.
#[derive(Debug, Clone, Default)]
struct Situation {
    /// Contexte de la dernière et de la première réponse.
    context: Option<(u64, u64)>,
    /// Demandes écrites par l'utilisateur.
    requests: usize,
    /// Ce titre a déjà été refusé.
    refused: bool,
    refusals: usize,
    /// Demandes écrites depuis le dernier « Continuer ici ».
    since_stay: Option<usize>,
    /// Une carte attend déjà.
    open: bool,
    /// Le dernier message vient de Merja.
    from_merja: bool,
    team: bool,
    routine: bool,
}

impl Situation {
    fn complete(&mut self, known: Option<&Stored>, items: &[ChatItem]) {
        self.refusals = known.map_or(0, |one| one.refused.len());
        let stayed = known.and_then(|one| one.stayed_at_ms);
        self.since_stay = stayed.map(|at| said_since(items, at));
        self.open = known.is_some_and(|one| one.card.is_some());
    }
}

/// Faut-il montrer la carte ? Merja en décide, pas l'IA.
fn worth(situation: &Situation) -> bool {
    let Situation {
        context,
        requests,
        refused,
        refusals,
        since_stay,
        open,
        from_merja,
        team,
        routine,
    } = *situation;
    let heavy = match context {
        Some((last, first)) => last >= MIN_CONTEXT && last >= first.saturating_mul(GROWTH),
        None => requests >= MIN_REQUESTS,
    };
    let settled = since_stay.is_none_or(|count| count >= SETTLED);
    heavy
        && settled
        && !refused
        && refusals < MAX_REFUSALS
        && !open
        && !from_merja
        && !team
        && !routine
}

/// Un titre tel qu'il se compare : sans casse, accents ni ponctuation.
fn key(title: &str) -> String {
    let mut plain = String::new();
    for c in title.to_lowercase().chars() {
        match c {
            'à' | 'á' | 'â' | 'ã' | 'ä' => plain.push('a'),
            'ç' => plain.push('c'),
            'è' | 'é' | 'ê' | 'ë' => plain.push('e'),
            'ì' | 'í' | 'î' | 'ï' => plain.push('i'),
            'ñ' => plain.push('n'),
            'ò' | 'ó' | 'ô' | 'õ' | 'ö' => plain.push('o'),
            'ù' | 'ú' | 'û' | 'ü' => plain.push('u'),
            'ÿ' => plain.push('y'),
            'œ' => plain.push_str("oe"),
            'æ' => plain.push_str("ae"),
            // Accents écrits à part.
            '\u{300}'..='\u{36f}' => {}
            c if c.is_alphanumeric() => plain.push(c),
            _ => plain.push(' '),
        }
    }
    plain.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Demandes de l'utilisateur, et si le dernier message du fil vient de Merja.
fn requests(items: &[ChatItem]) -> (usize, bool) {
    let said = items.iter().filter_map(|item| match &item.content {
        ChatContent::User { text, .. } => Some(team::is_notice(text)),
        _ => None,
    });
    said.fold((0, false), |(count, _), ours| (count + usize::from(!ours), ours))
}

/// Demandes de l'utilisateur depuis un moment donné.
fn said_since(items: &[ChatItem], since_ms: i64) -> usize {
    let said = items.iter().filter(|item| {
        matches!(&item.content, ChatContent::User { text, .. } if !team::is_notice(text))
            && item.at_ms.is_some_and(|at| at > since_ms)
    });
    said.count()
}

/// L'utilisateur a écrit autre chose depuis que la carte est là.
fn moved_on(items: &[ChatItem], since_ms: i64) -> bool {
    said_since(items, since_ms) > 0
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct Stored {
    #[serde(default)]
    card: Option<SessionTopic>,
    /// Titres refusés, tels qu'ils se comparent.
    #[serde(default)]
    refused: Vec<String>,
    #[serde(default)]
    stayed_at_ms: Option<i64>,
}

#[derive(Debug)]
pub struct Topics {
    paths: Paths,
    events: Events,
    list: Mutex<BTreeMap<String, Stored>>,
    /// Cartes dont la session s'ouvre : une seconde demande n'en ouvrirait pas une de plus.
    opening: Mutex<HashSet<String>>,
}

fn file(paths: &Paths) -> PathBuf {
    paths.state().join("topics.json")
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

fn no_card() -> ApiError {
    ApiError::not_found("topic_not_found", "no topic is waiting")
}

/// Genre et assistant d'une session qui ouvrirait le même outil.
fn same_tool(tool: Tool) -> (SessionKind, Option<String>) {
    match tool {
        Tool::Claude => (SessionKind::Claude, None),
        Tool::Codex => (SessionKind::Codex, None),
        Tool::Assistant(id) => (SessionKind::Assistant, Some(id.to_owned())),
    }
}

/// La session neuve : même outil, même dossier (copie comprise), même compte et même mode.
async fn open(app: &App, session: &Session, card: &SessionTopic) -> ApiResult<Session> {
    let tool = app.sessions.watched(&session.id).and_then(|info| info.tool).ok_or_else(no_card)?;
    let (kind, assistant) = same_tool(tool);
    let account_id = session.account_id.clone();
    let effort = match kind {
        SessionKind::Claude | SessionKind::Codex => {
            effort::advised_for(app, kind, account_id.clone(), &session.cwd, &card.request).await
        }
        _ => None,
    };
    let request = CreateSession {
        assistant,
        account_id,
        effort,
        name: Some(card.title.clone()),
        cwd: Some(session.cwd.clone()),
        cols: Some(session.cols),
        rows: Some(session.rows),
        permission_mode: session.permission_mode,
        prompt: Some(card.request.clone()),
        continues: Some(session.id.clone()),
        ..CreateSession::new(kind)
    };
    Ok(app.open_session(request, None).await?.0)
}

impl Topics {
    pub fn load(paths: &Paths, events: Events) -> std::io::Result<Self> {
        let list = read_json(&file(paths))?.unwrap_or_default();
        let (paths, list, opening) = (paths.clone(), Mutex::new(list), Mutex::default());
        Ok(Self { paths, events, list, opening })
    }

    fn save(&self, list: &BTreeMap<String, Stored>) -> std::io::Result<()> {
        create_private_dir(&self.paths.state())?;
        write_json(&file(&self.paths), list)
    }

    fn announce(&self, sessions: &Sessions, id: &str) {
        let shown = lock(&self.list).get(id).is_some_and(|one| one.card.is_some());
        sessions.set_topic(id, shown);
        // Les apps ne relisent qu'à l'événement de la session.
        sessions.announce(id);
        self.events.changed(system::Topic::Chat, Some(id.to_owned()));
    }

    /// Au démarrage de l'agent.
    pub fn announce_all(&self, sessions: &Sessions) {
        let ids: Vec<String> = lock(&self.list).keys().cloned().collect();
        for id in ids {
            self.announce(sessions, &id);
        }
    }

    #[must_use]
    pub fn read(&self, id: &str) -> TopicState {
        TopicState { topic: lock(&self.list).get(id).and_then(|one| one.card.clone()) }
    }

    /// Ce que la conversation dit d'elle-même. Les cartes et les refus s'ajoutent sous le verrou.
    async fn situation(app: &App, session: &Session) -> ApiResult<(Situation, Vec<ChatItem>)> {
        let (items, _) = recap::history(app, &session.id).await?;
        app.usage.refresh(&app.accounts()).await;
        let conversation = session.conversation_id.as_deref();
        let (requests, from_merja) = requests(&items);
        let situation = Situation {
            context: conversation.and_then(|one| app.usage.context(one)),
            requests,
            from_merja,
            team: session.team || session.lead.is_some(),
            routine: app.routines.opened(&session.id),
            ..Situation::default()
        };
        Ok((situation, items))
    }

    /// Avant un message de l'utilisateur : faut-il rappeler à l'outil de signaler un autre sujet ?
    /// Inutile tant que la carte serait refusée, ou s'il n'a pas de quoi le faire.
    pub async fn prepare(&self, app: &App, id: &str) {
        let info = app.sessions.watched(id).filter(|info| !info.visitor);
        if !info.and_then(|info| info.tool).is_some_and(Tool::has_journal) {
            return;
        }
        let Ok(session) = app.sessions.get(id) else { return };
        let Ok((mut situation, items)) = Self::situation(app, &session).await else { return };
        situation.complete(lock(&self.list).get(id), &items);
        // Celui qui part est de l'utilisateur, et compte.
        (situation.requests, situation.from_merja) = (situation.requests + 1, false);
        situation.since_stay = situation.since_stay.map(|count| count + 1);
        app.sessions.set_topical(id, worth(&situation));
    }

    /// Un outil signale un sujet. Rend ce qu'il doit faire.
    pub async fn propose(
        &self,
        app: &App,
        id: &str,
        title: &str,
        request: &str,
    ) -> ApiResult<&'static str> {
        let title = waits::clean(title, TITLE_LIMIT);
        let request = recap::plain(request, REQUEST_LIMIT);
        if title.is_empty() || pasteable(&request).is_err() {
            return Err(ApiError::invalid("invalid_topic", "a title and a request are needed"));
        }
        let session = app.sessions.get(id)?;
        let tool = app.sessions.watched(id).and_then(|info| info.tool);
        if !tool.is_some_and(Tool::has_journal) {
            return Ok(NO.now());
        }
        let (mut situation, items) = Self::situation(app, &session).await?;
        {
            let mut list = lock(&self.list);
            situation.complete(list.get(id), &items);
            situation.refused = list.get(id).is_some_and(|one| one.refused.contains(&key(&title)));
            if !worth(&situation) {
                return Ok(NO.now());
            }
            list.entry(id.to_owned()).or_default().card =
                Some(SessionTopic { title, request, created_at_ms: now_ms() });
            self.save(&list)
                .map_err(|error| ApiError::internal("the topic could not be saved", error))?;
        }
        self.announce(&app.sessions, id);
        Ok(SHOWN.now())
    }

    fn card(&self, id: &str) -> ApiResult<SessionTopic> {
        lock(&self.list).get(id).and_then(|one| one.card.clone()).ok_or_else(no_card)
    }

    /// Retire la carte. Fermée ou traitée ici, son titre ne sera plus proposé.
    fn dismiss(&self, sessions: &Sessions, id: &str, chosen: Option<TopicAction>) {
        {
            let mut list = lock(&self.list);
            let Some(one) = list.get_mut(id) else { return };
            let Some(card) = one.card.take() else { return };
            if matches!(chosen, Some(TopicAction::Stay | TopicAction::Close)) {
                one.refused.push(key(&card.title));
            }
            if chosen == Some(TopicAction::Stay) {
                one.stayed_at_ms = Some(now_ms());
            }
            if let Err(error) = self.save(&list) {
                tracing::error!(%error, "topics not saved");
            }
        }
        self.announce(sessions, id);
    }

    pub async fn decide(
        &self,
        app: &App,
        id: &str,
        action: TopicAction,
    ) -> ApiResult<TopicOutcome> {
        let session = app.sessions.get(id)?;
        let card = self.card(id)?;
        match action {
            TopicAction::Open => {
                if !lock(&self.opening).insert(id.to_owned()) {
                    return Err(no_card());
                }
                let opened = open(app, &session, &card).await;
                lock(&self.opening).remove(id);
                // En cas d'échec la carte reste.
                let opened = opened?;
                self.dismiss(&app.sessions, id, None);
                Ok(TopicOutcome { session: Some(opened) })
            }
            TopicAction::Stay => {
                let text = say!(
                    fr: "l'utilisateur veut traiter « {} » ici : fais-le maintenant, et ne propose plus \
                         ce sujet.",
                    en: "the user wants “{}” handled here: do it now, and do not suggest this topic \
                         again.",
                    card.title
                );
                app.queue.notify(app, id, &text)?;
                self.dismiss(&app.sessions, id, Some(action));
                Ok(TopicOutcome::default())
            }
            TopicAction::Close => {
                self.dismiss(&app.sessions, id, Some(action));
                Ok(TopicOutcome::default())
            }
        }
    }

    /// La session est fermée.
    pub fn forget(&self, sessions: &Sessions, id: &str) {
        {
            let mut list = lock(&self.list);
            if list.remove(id).is_none() {
                return;
            }
            if let Err(error) = self.save(&list) {
                tracing::error!(%error, "topics not saved");
            }
        }
        self.announce(sessions, id);
    }
}

/// Ferme les cartes dépassées, et oublie les sessions fermées.
pub async fn watch(app: Weak<App>) {
    loop {
        tokio::time::sleep(TICK).await;
        let Some(app) = app.upgrade() else { return };
        let app: Arc<App> = app;
        let list: Vec<(String, Option<i64>)> = lock(&app.topics.list)
            .iter()
            .map(|(id, one)| (id.clone(), one.card.as_ref().map(|card| card.created_at_ms)))
            .collect();
        for (id, shown) in list {
            if app.sessions.get(&id).is_err() {
                app.topics.forget(&app.sessions, &id);
            } else if let Some(since) = shown
                && !lock(&app.topics.opening).contains(&id)
                && let Ok(chat) = app.chats.read(&id, &crate::chat::Position::default()).await
                && moved_on(&chat.items, since)
            {
                app.topics.dismiss(&app.sessions, &id, None);
            }
        }
    }
}

/// L'outil MCP, donné à toute session Claude ou Codex.
#[must_use]
pub fn tool() -> Value {
    json!({
        "name": "new_topic",
        "description": Said { fr: "Propose à part une demande sans rapport, avant de la traiter.", en: "Sets an unrelated request aside, before handling it." }.now(),
        "inputSchema": { "type": "object", "required": ["title", "request"], "properties": {
            "title": { "type": "string" },
            "request": { "type": "string", "description": Said { fr: "La demande entière", en: "The whole request" }.now() },
        } },
    })
}

#[cfg(test)]
mod tests;
