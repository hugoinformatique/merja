use std::time::Duration;

use axum::body::Body;
use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use merja_protocol::chat::{Chat, ChatCommand, ChatReply, SavedFile, SavedImage, SendMessage};
use serde::Deserialize;
use serde_json::json;

use super::system::LargeBody;
use super::{Json, Shared, blocking};
use crate::chat::hook::HookCall;
use crate::chat::{Position, TOPIC_TOOL};
use crate::error::ApiResult;
use crate::files;
use crate::images::{self, MAX_IMAGE};

/// Moins que la patience du hook (`chat/hook.rs`).
const REMINDER_LIMIT: Duration = Duration::from_secs(1);

/// Appel de `merja-agent hook`, sur la socket d'administration seulement. La réponse à une demande
/// d'autorisation n'arrive qu'une fois la décision prise.
pub async fn hook(State(app): Shared, axum::Json(call): axum::Json<HookCall>) -> Response {
    let asked = call.asked().then(|| call.session.clone());
    let reminder = async {
        let session = asked?;
        // L'outil attend : mieux vaut un rappel manqué qu'un message retenu.
        tokio::time::timeout(REMINDER_LIMIT, app.topics.prepare(&app, &session)).await.ok()?;
        app.sessions.wants_topic(&session).then(|| {
            json!({ "hookSpecificOutput": {
                "hookEventName": "UserPromptSubmit", "additionalContext": TOPIC_TOOL.now(),
            } })
        })
    };
    let (decision, reminder) = tokio::join!(app.chats.hook(call), reminder);
    match decision.or(reminder) {
        Some(answer) => axum::Json(answer).into_response(),
        None => StatusCode::NO_CONTENT.into_response(),
    }
}

/// Fil d'une session Claude Code ou Codex.
#[utoipa::path(get, path = "/v1/sessions/{id}/chat", params(("id" = String, Path), Position), responses((status = 200, body = Chat)), security(("token" = [])))]
pub async fn read(
    State(app): Shared,
    Path(id): Path<String>,
    Query(position): Query<Position>,
) -> ApiResult<axum::Json<Chat>> {
    app.chats.read(&id, &position).await.map(axum::Json)
}

/// Fil d'un sous-agent, en lecture seule.
#[utoipa::path(get, path = "/v1/sessions/{id}/chat/agents/{agent}", params(("id" = String, Path), ("agent" = String, Path), Position), responses((status = 200, body = Chat)), security(("token" = [])))]
pub async fn agent(
    State(app): Shared,
    Path((id, agent)): Path<(String, String)>,
    Query(position): Query<Position>,
) -> ApiResult<axum::Json<Chat>> {
    app.chats.read_agent(&id, &agent, &position).await.map(axum::Json)
}

/// Envoie un message ou une commande « / », comme si on l'écrivait dans le terminal.
#[utoipa::path(post, path = "/v1/sessions/{id}/chat/messages", params(("id" = String, Path)), request_body = SendMessage, responses((status = 202)), security(("token" = [])))]
pub async fn send(
    State(app): Shared,
    Path(id): Path<String>,
    Json(message): Json<SendMessage>,
) -> ApiResult<StatusCode> {
    let mut text = message.text;
    if !message.files.is_empty() {
        // L'identifiant de l'adresse ne désigne un dossier que s'il est celui d'une session.
        let session = app.sessions.get(&id)?.id;
        files::settle(&app.paths, &session, &message.files).await;
        text = files::attach(&app.paths, &session, &text, &message.files)?;
    }
    app.topics.prepare(&app, &id).await;
    app.chats.send(&id, &text, &message.images).await?;
    Ok(StatusCode::ACCEPTED)
}

/// Dépose une image (PNG, JPEG, GIF ou WebP, 5 Mo au plus) pour un prochain message de la session.
#[utoipa::path(post, path = "/v1/sessions/{id}/images", params(("id" = String, Path)), request_body(content = Vec<u8>, content_type = "application/octet-stream"), responses((status = 201, body = SavedImage)), security(("token" = [])))]
pub async fn add_image(
    State(app): Shared,
    Path(id): Path<String>,
    LargeBody(data): LargeBody<MAX_IMAGE>,
) -> ApiResult<(StatusCode, axum::Json<SavedImage>)> {
    let session = app.sessions.get(&id)?.id;
    let paths = app.paths.clone();
    let saved = blocking(move || {
        images::sweep(&paths);
        images::save(&paths, &session, &data)
    })
    .await??;
    Ok((StatusCode::CREATED, axum::Json(saved)))
}

#[derive(Debug, Deserialize, utoipa::IntoParams)]
#[into_params(parameter_in = Query)]
pub struct FileQuery {
    /// Nom d'origine du fichier. L'agent le nettoie avant de s'en servir.
    name: String,
}

/// Dépose un fichier de tout type (100 Mo au plus) pour un prochain message de la session.
#[utoipa::path(post, path = "/v1/sessions/{id}/files", params(("id" = String, Path), FileQuery), request_body(content = Vec<u8>, content_type = "application/octet-stream"), responses((status = 201, body = SavedFile)), security(("token" = [])))]
pub async fn add_file(
    State(app): Shared,
    Path(id): Path<String>,
    Query(query): Query<FileQuery>,
    headers: HeaderMap,
    body: Body,
) -> ApiResult<(StatusCode, axum::Json<SavedFile>)> {
    let session = app.sessions.get(&id)?.id;
    let declared = headers.get(header::CONTENT_LENGTH).and_then(|value| value.to_str().ok());
    // Refusé avant de rien écrire, quand la taille est annoncée.
    if declared.and_then(|value| value.parse().ok()).is_some_and(|size: u64| size > files::MAX_FILE)
    {
        return Err(files::too_large());
    }
    let paths = app.paths.clone();
    blocking(move || images::sweep(&paths)).await?;
    let body = body.into_data_stream();
    let saved = files::save(&app.paths, &session, &query.name, body, files::LIMITS).await?;
    Ok((StatusCode::CREATED, axum::Json(saved)))
}

/// Arrête ce que l'outil est en train de faire.
#[utoipa::path(post, path = "/v1/sessions/{id}/chat/interrupt", params(("id" = String, Path)), responses((status = 202)), security(("token" = [])))]
pub async fn interrupt(State(app): Shared, Path(id): Path<String>) -> ApiResult<StatusCode> {
    app.chats.interrupt(&id).await?;
    // La suite partirait aussitôt, alors que quelque chose ne va pas.
    app.queue.hold_back(&app.sessions, &id);
    Ok(StatusCode::ACCEPTED)
}

/// Répond à une question ou à une demande d'autorisation.
#[utoipa::path(post, path = "/v1/sessions/{id}/chat/requests/{request}", params(("id" = String, Path), ("request" = String, Path)), request_body = ChatReply, responses((status = 204)), security(("token" = [])))]
pub async fn reply(
    State(app): Shared,
    Path((id, request)): Path<(String, String)>,
    Json(reply): Json<ChatReply>,
) -> ApiResult<StatusCode> {
    if let Some(left) = app.chats.reply(&id, &request, reply).await? {
        app.queue.first(&app, &id, left)?;
    }
    Ok(StatusCode::NO_CONTENT)
}

/// Commandes « / » proposées par l'outil dans ce dossier.
#[utoipa::path(get, path = "/v1/sessions/{id}/chat/commands", params(("id" = String, Path)), responses((status = 200, body = Vec<ChatCommand>)), security(("token" = [])))]
pub async fn commands(
    State(app): Shared,
    Path(id): Path<String>,
) -> ApiResult<axum::Json<Vec<ChatCommand>>> {
    app.chats.commands(&id).await.map(axum::Json)
}
