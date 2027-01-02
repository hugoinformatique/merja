//! Coque de Merja pour Mac et Windows : fenêtre, secrets, menu et mises à jour. Tout le reste est dans
//! `merja-client`.

// Sans cela, Windows ouvre une console à côté de l'app.
#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

mod frame;
mod keychain;
#[cfg(target_os = "macos")]
mod menu;
mod panel;
mod sound;
mod tray;
mod update;
mod words;

use std::path::PathBuf;
use std::sync::{Arc, Mutex, PoisonError};

use merja_client::appearance::Appearance;
use merja_client::core::{Core, Host};
use merja_client::failure::{Failure, Outcome};
use merja_client::install::Agents;
use merja_client::legacy::{self, Inherited};
use merja_client::panel::{Listeners, MAIN, PANEL};
use merja_client::pulse::Pulse;
use merja_client::secrets::Secrets;
use merja_client::web::Web;
use serde::Deserialize;
use serde_json::{Value, json};
use tauri::ipc::{Channel, InvokeResponseBody};
use tauri::{AppHandle, Manager, RunEvent, State, Theme, WebviewWindow, WindowEvent};
use tauri_plugin_dialog::DialogExt;
use tokio::sync::watch;

/// Pages à l'écoute, une par fenêtre.
#[derive(Default)]
struct Listener(Mutex<Listeners<Channel<Value>>>);

impl Listener {
    fn send(&self, event: &Value) {
        let listeners = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        for channel in listeners.audience(event) {
            let _ = channel.send(event.clone());
        }
    }
}

type Shared<'a> = State<'a, Arc<Core>>;

#[tauri::command]
fn subscribe(
    window: WebviewWindow,
    listener: State<'_, Arc<Listener>>,
    panel: State<'_, panel::Panel>,
    events: Channel<Value>,
) {
    // Une page qui arrive après le premier clic doit savoir qu'elle est montrée.
    if window.label() == PANEL {
        let _ = events.send(json!({ "type": "panel", "shown": panel.shown() }));
    } else {
        frame::greet(&window, &events);
    }
    listener.0.lock().unwrap_or_else(PoisonError::into_inner).set(window.label(), events);
}

#[tauri::command]
async fn call(core: Shared<'_>, name: String, args: Value) -> Outcome<Value> {
    core.dispatch(&name, args).await
}

#[tauri::command]
async fn terminal_open(
    core: Shared<'_>,
    server: String,
    session: String,
    cols: u16,
    rows: u16,
    output: Channel<InvokeResponseBody>,
) -> Outcome<u64> {
    let sink = Arc::new(move |message: Vec<u8>| {
        let _ = output.send(InvokeResponseBody::Raw(message));
    });
    core.terminal_open(&server, session, cols, rows, sink).await
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum Action {
    Input(Vec<u8>),
    Resize(u16, u16),
    Theme(String, String),
    Drawn(usize),
    Close,
}

#[tauri::command]
fn terminal_action(core: Shared<'_>, handle: u64, action: Action) {
    match action {
        Action::Input(data) => core.terminal(handle, |terminal| terminal.input(data)),
        Action::Resize(cols, rows) => core.terminal(handle, |terminal| terminal.resize(cols, rows)),
        Action::Theme(front, back) => core.terminal(handle, |terminal| terminal.theme(front, back)),
        Action::Drawn(size) => core.terminal(handle, |terminal| terminal.drawn(size)),
        Action::Close => core.terminal_close(handle),
    }
}

/// Ouvre un lien dans le navigateur. Un programme distant ne doit pas pouvoir ouvrir autre chose.
#[tauri::command]
fn open_url(url: String) -> Outcome<()> {
    let web = ["https://", "http://"].iter().any(|scheme| url.starts_with(scheme));
    if !web || url.chars().any(char::is_control) {
        return Err(Failure::with("link_refused", url));
    }
    tauri_plugin_opener::open_url(url, None::<&str>)
        .map_err(|error| Failure::with("link_failed", error))
}

#[tauri::command]
async fn pick_file(app: AppHandle, title: String) -> Outcome<Option<PathBuf>> {
    let mut dialog = app.dialog().file().set_title(title);
    if let Ok(home) = app.path().home_dir() {
        dialog = dialog.set_directory(home.join(".ssh"));
    }
    let (sender, mut receiver) = tauri::async_runtime::channel(1);
    dialog.pick_file(move |file| {
        let _ = sender.try_send(file);
    });
    let file = receiver.recv().await.flatten();
    Ok(file.and_then(|file| file.into_path().ok()))
}

/// Nom du PC tel qu'affiché dans les paramètres. `COMPUTERNAME` est coupé à 15 lettres majuscules.
#[cfg(windows)]
fn device_name() -> String {
    let key =
        windows_registry::LOCAL_MACHINE.open(r"SYSTEM\CurrentControlSet\Services\Tcpip\Parameters");
    key.and_then(|key| key.get_string("Hostname"))
        .ok()
        .or_else(|| std::env::var("COMPUTERNAME").ok())
        .map(|name| name.trim().chars().take(60).collect::<String>())
        .filter(|name| !name.is_empty())
        .unwrap_or_else(|| "PC".to_owned())
}

/// Nom du Mac tel qu'affiché dans les réglages système.
#[cfg(target_os = "macos")]
fn device_name() -> String {
    std::process::Command::new("/usr/sbin/scutil")
        .args(["--get", "ComputerName"])
        .output()
        .ok()
        .and_then(|output| String::from_utf8(output.stdout).ok())
        .map(|name| name.trim().chars().take(60).collect::<String>())
        .filter(|name| !name.is_empty())
        .unwrap_or_else(|| "Mac".to_owned())
}

fn core(
    app: &AppHandle,
    listener: Arc<Listener>,
    pulses: watch::Sender<Pulse>,
) -> Result<Arc<Core>, Box<dyn std::error::Error>> {
    let window = app.clone();
    let speaker = app.clone();
    let menus = app.clone();
    // Sur Windows, le dossier « Roaming » suivrait l'utilisateur sur d'autres PC, où les secrets ne sont pas.
    #[cfg(windows)]
    let data = app.path().app_local_data_dir()?;
    #[cfg(not(windows))]
    let data = app.path().app_data_dir()?;
    let mut secrets: Arc<dyn Secrets> =
        Arc::new(keychain::Keychain(app.config().identifier.clone()));
    if let Some(former) = legacy::former(&data) {
        if let Err(error) = legacy::adopt(&data, &former) {
            tracing::warn!(%error, "the settings of the former app could not be read");
        }
        secrets =
            Arc::new(Inherited { current: secrets, former: Arc::new(keychain::Keychain(former)) });
    }
    let host = Host {
        data,
        agents: Agents(app.path().resource_dir()?.join("agent")),
        secrets,
        device: device_name(),
        web: Web::Live,
        emit: Arc::new(move |event| listener.send(&event)),
        // Vaut pour toute l'app : verre, menus et page web, dont `prefers-color-scheme` suit.
        appear: Arc::new(move |appearance| {
            window.set_theme(match appearance {
                Appearance::System => None,
                Appearance::Light => Some(Theme::Light),
                Appearance::Dark => Some(Theme::Dark),
            });
        }),
        // La langue de l'interface du système, pas son format régional.
        locale: sys_locale::get_locale().unwrap_or_default(),
        speak: Arc::new(move |_| {
            let app = menus.clone();
            // Les menus du Mac ne se touchent que depuis le fil principal.
            let _ = menus.run_on_main_thread(move || {
                if let Err(error) = speak(&app) {
                    tracing::warn!(%error, "the menus kept their former language");
                }
            });
        }),
        pulse: Arc::new(move |pulse| drop(pulses.send(pulse))),
        play: Arc::new(move |cue| sound::play(&speaker, cue)),
    };
    // Le cœur lance des tâches : il lui faut l'exécuteur de Tauri.
    Ok(tauri::async_runtime::block_on(async { Core::new(host) })?)
}

/// Écrit les menus dans la langue de l'app : à l'ouverture, puis à chaque changement.
fn speak(app: &AppHandle) -> tauri::Result<()> {
    #[cfg(target_os = "macos")]
    app.set_menu(menu::build(app, &words::of(app.state::<Arc<Core>>().spoken()).menu)?)?;
    tray::speak(app)
}

fn main() -> tauri::Result<()> {
    let filter = tracing_subscriber::EnvFilter::try_from_env("MERJA_LOG");
    let filter = filter.unwrap_or_else(|_| "warn,merja_client=info".into());
    tracing_subscriber::fmt().with_env_filter(filter).init();

    let listener = Arc::new(Listener::default());
    let from_menu = Arc::clone(&listener);
    let builder = tauri::Builder::default();
    // Relancer Merja montre celle qui tourne déjà. macOS s'en charge seul. À déclarer en premier.
    #[cfg(windows)]
    let builder = builder.plugin(tauri_plugin_single_instance::init(|app, _, _| tray::show(app)));
    #[cfg(windows)]
    let builder = builder.manage(frame::opening::Opened::default()).on_permission_request(
        // Sinon WebView2 demande en anglais si « tauri.localhost » peut utiliser le micro. La page est celle de
        // l'app, elle ne l'ouvre que sur « Dicter », et le réglage de confidentialité de Windows reste le maître.
        |_, kind| match kind {
            tauri::webview::PermissionKind::Microphone => tauri::webview::PermissionResponse::Allow,
            _ => tauri::webview::PermissionResponse::Default,
        },
    );
    let places = tauri_plugin_window_state::Builder::default();
    // `frame::opening` décide quand montrer la fenêtre.
    #[cfg(windows)]
    let places = places.with_state_flags(
        tauri_plugin_window_state::StateFlags::all()
            - tauri_plugin_window_state::StateFlags::VISIBLE,
    );
    let app = builder
        .plugin(tauri_plugin_dialog::init())
        // La place du panneau se calcule à chaque ouverture : la mémoriser n'aurait pas de sens.
        .plugin(places.with_denylist(&[PANEL]).build())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .on_menu_event(move |app, event| match event.id().as_ref() {
            tray::SHOW => tray::show(app),
            tray::QUIT => update::leave(app),
            id => {
                // Choisi dans l'icône, fenêtre peut-être fermée.
                #[cfg(windows)]
                tray::show(app);
                from_menu.send(&json!({ "type": "menu", "id": id }));
            }
        })
        .manage(Arc::clone(&listener))
        .manage(update::Pending::default())
        .manage(panel::Panel::default())
        .manage(frame::Maximized::default())
        .setup(move |app| {
            let (sender, pulses) = watch::channel(Pulse::default());
            let core = core(app.handle(), listener, sender)?;
            app.manage(core);
            tray::start(app.handle(), pulses)?;
            speak(app.handle())?;
            panel::create(app.handle())?;
            #[cfg(windows)]
            frame::opening::limit(app.handle().clone());
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            subscribe,
            call,
            terminal_open,
            terminal_action,
            open_url,
            pick_file,
            update::update_check,
            update::update_install,
            update::relaunch,
            panel::panel_hide,
            panel::panel_open,
            frame::window_gesture,
            #[cfg(windows)]
            frame::opening::window_ready,
        ])
        .build(tauri::generate_context!())?;

    app.run(|app, event| match event {
        // Seule la grande fenêtre compte : le panneau dit lui-même ce qu'on y a vu.
        RunEvent::WindowEvent { label, event: WindowEvent::Focused(focused), .. }
            if label == MAIN =>
        {
            let core = Arc::clone(&app.state::<Arc<Core>>());
            core.attend(focused);
            // Au retour dans l'app, une liaison morte pendant la veille est refaite sans attendre.
            if focused {
                tauri::async_runtime::spawn(async move { core.dispatch("poke", json!({})).await });
            }
        }
        RunEvent::WindowEvent { label, event: WindowEvent::Resized(_), .. } if label == MAIN => {
            frame::resized(app);
        }
        // Alt+F4 dans le panneau.
        RunEvent::WindowEvent { label, event: WindowEvent::CloseRequested { api, .. }, .. }
            if label == PANEL =>
        {
            api.prevent_close();
            panel::hide(app);
        }
        // Fermer la fenêtre laisse l'icône suivre les agents. ⌘Q quitte, ou le menu de l'icône.
        RunEvent::WindowEvent { label, event: WindowEvent::CloseRequested { api, .. }, .. } => {
            api.prevent_close();
            if let Some(window) = app.get_webview_window(&label) {
                let _ = window.hide();
            }
        }
        #[cfg(target_os = "macos")]
        RunEvent::Reopen { .. } => tray::show(app),
        _ => {}
    });
    Ok(())
}
