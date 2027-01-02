//! Icône de la barre de menus du Mac, ou de la zone de notification de Windows : ce que font les agents,
//! même fenêtre fermée.

use std::sync::Arc;
use std::time::Duration;

use merja_client::core::Core;
use merja_client::glyph;
use merja_client::panel::MAIN;
use merja_client::pulse::{Mood, Pulse};
use tauri::menu::{Menu, MenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Manager, Wry};
use tokio::sync::watch;

use crate::panel;
use crate::words::{self, Words};

pub const ID: &str = "activity";
pub const SHOW: &str = "show";
pub const QUIT: &str = "quit";

/// « Réduire les animations », dans les réglages d'accessibilité du Mac.
#[cfg(target_os = "macos")]
fn still() -> bool {
    std::process::Command::new("/usr/bin/defaults")
        .args(["read", "com.apple.universalaccess", "reduceMotion"])
        .output()
        .is_ok_and(|output| output.stdout.starts_with(b"1"))
}

/// « Effets d'animation », dans les paramètres d'accessibilité de Windows.
#[cfg(windows)]
fn still() -> bool {
    use windows::UI::ViewManagement::UISettings;
    UISettings::new().and_then(|settings| settings.AnimationsEnabled()).is_ok_and(|on| !on)
}

/// Le clic droit, pour qui ne veut que la fenêtre ou quitter. Windows n'a pas de barre de menus : ce qu'elle
/// contient d'utile hors de la fenêtre est ici.
fn menu(app: &AppHandle) -> tauri::Result<Menu<Wry>> {
    let words = spoken(app);
    let item = |id: &str, text: &str| MenuItem::with_id(app, id, text, true, None::<&str>);
    let menu = Menu::with_items(app, &[&item(SHOW, words.open)?])?;
    #[cfg(windows)]
    {
        menu.append(&item("settings", words.settings)?)?;
        menu.append(&item("update", words.update)?)?;
        menu.append(&tauri::menu::PredefinedMenuItem::separator(app)?)?;
    }
    menu.append(&item(QUIT, words.quit)?)?;
    Ok(menu)
}

/// ctrl-clic vaut clic droit : le menu s'ouvre, pas le panneau.
#[cfg(target_os = "macos")]
fn control_held() -> bool {
    use objc2_app_kit::{NSEvent, NSEventModifierFlags};
    NSEvent::modifierFlags_class().contains(NSEventModifierFlags::Control)
}

/// Sur Windows, le panneau s'ouvre au relâchement : la barre des tâches prend le clavier pendant l'appui, et
/// le refermerait aussitôt.
#[cfg(windows)]
fn clicked(tray: &TrayIcon<Wry>, event: &TrayIconEvent) {
    let TrayIconEvent::Click { button, button_state, .. } = event else { return };
    match (button, button_state) {
        (MouseButton::Left, MouseButtonState::Down) => panel::pressed(tray.app_handle()),
        (MouseButton::Left, MouseButtonState::Up) => panel::released(tray.app_handle()),
        _ => panel::hide(tray.app_handle()),
    }
}

#[cfg(not(windows))]
fn clicked(tray: &TrayIcon<Wry>, event: &TrayIconEvent) {
    let TrayIconEvent::Click { button, button_state: MouseButtonState::Down, .. } = event else {
        return;
    };
    match button {
        MouseButton::Left if !control_held() => panel::toggle(tray.app_handle()),
        _ => panel::hide(tray.app_handle()),
    }
}

fn hint(pulse: &Pulse, words: &Words) -> String {
    let count = |mood| pulse.lines.iter().filter(|line| line.mood == mood).count();
    match (count(Mood::Asking), count(Mood::Working), count(Mood::Done)) {
        (0, 0, 0) => "Merja".to_owned(),
        (0, 0, _) => words.done.to_owned(),
        (0, working, _) => (words.working)(working),
        (asking, ..) => (words.asking)(asking),
    }
}

fn spoken(app: &AppHandle) -> &'static Words {
    words::of(app.state::<Arc<Core>>().spoken())
}

/// Réécrit le menu de l'icône après un changement de langue. L'infobulle suit dès qu'un agent change d'état.
pub fn speak(app: &AppHandle) -> tauri::Result<()> {
    let Some(tray) = app.tray_by_id(ID) else { return Ok(()) };
    tray.set_menu(Some(menu(app)?))
}

/// Pose l'icône et la tient à jour. Une erreur d'affichage ne doit pas gêner l'app.
pub fn start(app: &AppHandle, pulses: watch::Receiver<Pulse>) -> tauri::Result<()> {
    let (frames, _) = glyph::frames(Mood::Idle, true);
    let tray = TrayIconBuilder::with_id(ID);
    #[cfg(not(windows))]
    let tray = tray.icon_templated(image(&frames[0]));
    #[cfg(windows)]
    let tray = tray.icon(taskbar::image(&frames[0], taskbar::light()));
    let tray = tray
        .tooltip("Merja")
        .menu(&menu(app)?)
        .show_menu_on_left_click(false)
        .on_tray_icon_event(|tray, event| clicked(tray, &event))
        .build(app)?;
    tauri::async_runtime::spawn(live(tray, pulses));
    Ok(())
}

#[cfg(not(windows))]
fn image(pixels: &[u8]) -> tauri::image::Image<'_> {
    tauri::image::Image::new(pixels, glyph::WIDTH, glyph::HEIGHT)
}

/// La barre des tâches de Windows, claire ou sombre : elle a son réglage, distinct de celui des apps.
#[cfg(windows)]
mod taskbar {
    use std::time::Duration;

    use merja_client::glyph;
    use tauri::image::Image;

    /// Délai pour suivre un changement de couleur de la barre.
    const CHECK: Duration = Duration::from_secs(5);

    pub fn light() -> bool {
        const KEY: &str = r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
        let key = windows_registry::CURRENT_USER.open(KEY);
        key.and_then(|key| key.get_u32("SystemUsesLightTheme")).is_ok_and(|value| value == 1)
    }

    /// Attend que la barre n'ait plus cette couleur.
    pub async fn changed(from: bool) {
        while light() == from {
            tokio::time::sleep(CHECK).await;
        }
    }

    pub fn image(frame: &[u8], light: bool) -> Image<'static> {
        Image::new_owned(glyph::square(frame, light), glyph::WIDTH, glyph::WIDTH)
    }
}

/// macOS teinte l'icône lui-même : rien à suivre.
#[cfg(not(windows))]
mod taskbar {
    pub fn light() -> bool {
        false
    }

    pub async fn changed(_: bool) {
        std::future::pending::<()>().await;
    }
}

#[cfg(not(windows))]
fn paint(tray: &TrayIcon<Wry>, frame: &[u8], _: bool) {
    let _ = tray.set_icon_templated(Some(image(frame)));
}

#[cfg(windows)]
fn paint(tray: &TrayIcon<Wry>, frame: &[u8], light: bool) {
    let _ = tray.set_icon(Some(taskbar::image(frame, light)));
}

async fn live(tray: TrayIcon<Wry>, mut pulses: watch::Receiver<Pulse>) {
    let mut mood = Mood::Idle;
    let (mut frames, mut back) = glyph::frames(mood, true);
    let mut at = 0;
    // Déjà posée par `start`.
    let mut shown = frames[0].clone();
    let mut light = taskbar::light();
    loop {
        let moving = frames.len() > 1 && at < frames.len();
        tokio::select! {
            changed = pulses.changed() => {
                if changed.is_err() {
                    return;
                }
                let pulse = pulses.borrow_and_update().clone();
                let _ = tray.set_tooltip(Some(hint(&pulse, spoken(tray.app_handle()))));
                if pulse.mood == mood {
                    continue;
                }
                mood = pulse.mood;
                (frames, back) = glyph::frames(mood, still());
                at = 0;
            }
            () = tokio::time::sleep(Duration::from_millis(glyph::BEAT_MS)), if moving => {}
            () = taskbar::changed(light) => {
                light = taskbar::light();
                paint(&tray, &shown, light);
                continue;
            }
        }
        let Some(frame) = frames.get(at) else { continue };
        // Une image identique ne vaut pas un nouvel affichage.
        if shown != *frame {
            paint(&tray, frame, light);
            shown.clone_from(frame);
        }
        at += 1;
        // Une animation qui reprend à sa dernière image est finie.
        if at == frames.len() && back + 1 < frames.len() {
            at = back;
        }
    }
}

/// Ramène la fenêtre, fermée ou cachée derrière d'autres.
pub fn show(app: &AppHandle) {
    if let Some(window) = app.get_webview_window(MAIN) {
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
}
