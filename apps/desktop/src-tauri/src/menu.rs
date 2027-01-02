//! Barre de menus du Mac. Windows n'en a pas : les raccourcis y passent par la page, le reste par l'icône de
//! la zone de notification. Les entrées propres à Merja sont transmises à l'interface par leur identifiant.

use tauri::menu::{AboutMetadata, Menu, MenuItem, PredefinedMenuItem, Submenu};
use tauri::{AppHandle, Wry};

use crate::words::Bar;

pub fn build(app: &AppHandle, words: &Bar) -> tauri::Result<Menu<Wry>> {
    let item =
        |id: &str, text: &str, keys: Option<&str>| MenuItem::with_id(app, id, text, true, keys);
    let line = || PredefinedMenuItem::separator(app);
    let about = AboutMetadata {
        version: Some(merja_client::core::VERSION.to_owned()),
        ..Default::default()
    };
    let merja = Submenu::with_items(
        app,
        "Merja",
        true,
        &[
            &PredefinedMenuItem::about(app, Some(words.about), Some(about))?,
            &item("update", words.update, None)?,
            &line()?,
            &item("settings", words.settings, Some("Cmd+,"))?,
            &line()?,
            &PredefinedMenuItem::hide(app, Some(words.hide))?,
            &PredefinedMenuItem::hide_others(app, Some(words.hide_others))?,
            &PredefinedMenuItem::show_all(app, Some(words.show_all))?,
            &line()?,
            &PredefinedMenuItem::quit(app, Some(words.quit))?,
        ],
    )?;
    let session = Submenu::with_items(
        app,
        words.session,
        true,
        &[
            &item("session", words.new_session, Some("Cmd+N"))?,
            &item("terminal", words.new_terminal, Some("Cmd+T"))?,
            &line()?,
            &item("close", words.close, Some("Cmd+W"))?,
        ],
    )?;
    let edit = Submenu::with_items(
        app,
        words.edit,
        true,
        &[
            &PredefinedMenuItem::undo(app, Some(words.undo))?,
            &PredefinedMenuItem::redo(app, Some(words.redo))?,
            &line()?,
            &PredefinedMenuItem::cut(app, Some(words.cut))?,
            &PredefinedMenuItem::copy(app, Some(words.copy))?,
            &PredefinedMenuItem::paste(app, Some(words.paste))?,
            &PredefinedMenuItem::select_all(app, Some(words.select_all))?,
            &line()?,
            &item("find", words.find, Some("Cmd+F"))?,
        ],
    )?;
    let view = Submenu::with_items(
        app,
        words.view,
        true,
        &[
            &item("palette", words.palette, Some("Cmd+K"))?,
            &line()?,
            &item("mode", words.mode, Some("Cmd+J"))?,
            &item("sidebar", words.sidebar, Some("Cmd+B"))?,
            &item("inspector", words.inspector, Some("Cmd+I"))?,
            &line()?,
            &PredefinedMenuItem::fullscreen(app, Some(words.fullscreen))?,
        ],
    )?;
    let window = Submenu::with_items(
        app,
        words.window,
        true,
        &[
            &PredefinedMenuItem::minimize(app, Some(words.minimize))?,
            &PredefinedMenuItem::maximize(app, Some(words.zoom))?,
            &line()?,
            &item("previous", words.previous, None)?,
            &item("next", words.next, None)?,
        ],
    )?;
    Menu::with_items(app, &[&merja, &session, &edit, &view, &window])
}
