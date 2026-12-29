//! Mises à jour signées de l'app.
//!
//! L'adresse et la clé publique sont fixées à la compilation par `MERJA_UPDATE_URL` et
//! `MERJA_UPDATE_PUBKEY`. Sans elles, l'app ne cherche rien et ne contacte personne.

use std::sync::{Mutex, PoisonError};

use merja_client::failure::{Failure, Outcome};
use serde::Serialize;
#[cfg(windows)]
use tauri::Manager;
use tauri::ipc::Channel;
use tauri::{AppHandle, State};
use tauri_plugin_updater::{Update, UpdaterExt};

const URL: Option<&str> = option_env!("MERJA_UPDATE_URL");
const PUBKEY: Option<&str> = option_env!("MERJA_UPDATE_PUBKEY");

/// Mise à jour trouvée, en attente de l'accord de l'utilisateur.
#[derive(Default)]
pub struct Pending {
    found: Mutex<Option<Update>>,
    /// Windows : téléchargée et vérifiée. L'installer ferme l'app, donc seulement au redémarrage.
    #[cfg(windows)]
    ready: Mutex<Option<(Update, Vec<u8>)>>,
}

#[derive(Serialize)]
pub struct Available {
    version: String,
    notes: Option<String>,
}

fn failed(error: impl std::fmt::Display) -> Failure {
    Failure::with("update_failed", error)
}

fn unreachable(error: impl std::fmt::Display) -> Failure {
    Failure::with("update_check_failed", error)
}

#[tauri::command]
pub async fn update_check(
    app: AppHandle,
    pending: State<'_, Pending>,
) -> Outcome<Option<Available>> {
    let (Some(url), Some(key)) = (URL.filter(|url| !url.is_empty()), PUBKEY) else {
        return Err(Failure::new("updates_off"));
    };
    let endpoint = url.parse().map_err(unreachable)?;
    let updater =
        app.updater_builder().pubkey(key).endpoints(vec![endpoint]).map_err(unreachable)?;
    let update = updater.build().map_err(unreachable)?.check().await.map_err(unreachable)?;
    let available = update
        .as_ref()
        .map(|update| Available { version: update.version.clone(), notes: update.body.clone() });
    *pending.found.lock().unwrap_or_else(PoisonError::into_inner) = update;
    Ok(available)
}

/// Télécharge, vérifie la signature et remplace l'app. Sans `relaunch`, celle qui tourne continue et la
/// nouvelle s'ouvre au lancement suivant ; sur Windows, elle attend [`relaunch`].
#[tauri::command]
pub async fn update_install(
    app: AppHandle,
    pending: State<'_, Pending>,
    progress: Channel<Option<f64>>,
    relaunch: bool,
) -> Outcome<()> {
    let update = pending.found.lock().unwrap_or_else(PoisonError::into_inner).clone();
    let update = update.ok_or(Failure::new("update_failed"))?;
    let mut received = 0_usize;
    let advance = |size: usize, total: Option<u64>| {
        received += size;
        #[allow(clippy::cast_precision_loss)]
        let part = total.map(|total| received as f64 / total.max(1) as f64);
        let _ = progress.send(part);
    };
    #[cfg(windows)]
    {
        let bytes = update.download(advance, || {}).await.map_err(failed)?;
        *pending.ready.lock().unwrap_or_else(PoisonError::into_inner) = Some((update, bytes));
        if relaunch { self::relaunch(app, pending) } else { Ok(()) }
    }
    #[cfg(not(windows))]
    {
        update.download_and_install(advance, || {}).await.map_err(failed)?;
        if relaunch {
            app.restart()
        }
        Ok(())
    }
}

#[cfg(not(windows))]
#[tauri::command]
pub fn relaunch(app: AppHandle) {
    app.restart()
}

/// L'installateur ferme l'app, la remplace et la rouvre.
#[cfg(windows)]
#[tauri::command]
pub fn relaunch(app: AppHandle, pending: State<'_, Pending>) -> Outcome<()> {
    let ready = pending.ready.lock().unwrap_or_else(PoisonError::into_inner).take();
    match ready {
        Some((update, bytes)) => update.install(bytes).map_err(failed),
        None => app.restart(),
    }
}

/// Quitter avec une mise à jour en attente l'installe : la prochaine ouverture est la nouvelle version. Une
/// fermeture de session de Windows ne passe pas par ici, et n'est donc jamais retenue par un installateur.
#[cfg(windows)]
pub fn leave(app: &AppHandle) {
    let ready = {
        let pending = app.state::<Pending>();
        let mut ready = pending.ready.lock().unwrap_or_else(PoisonError::into_inner);
        ready.take()
    };
    if let Some((update, bytes)) = ready
        && let Err(error) = update.restart_after_install(false).install(bytes)
    {
        tracing::warn!(%error, "the pending update could not be installed");
    }
    app.exit(0);
}

#[cfg(not(windows))]
pub fn leave(app: &AppHandle) {
    app.exit(0);
}
