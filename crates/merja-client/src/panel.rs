//! Ce que le panneau de la barre de menus a de calculable : sa place, et à qui vont les événements.
//! La coque, qui ne se compile que pour macOS et Windows, s'en sert ; les essais tournent ici.

use std::collections::BTreeMap;

use serde_json::Value;

/// Noms des fenêtres de l'app.
pub const MAIN: &str = "main";
pub const PANEL: &str = "panel";

/// Écart avec la barre de menus, et avec les bords de l'écran.
const GAP: f64 = 6.0;
const MARGIN: f64 = 8.0;

/// Rectangle à la manière d'`AppKit` : l'origine est en bas à gauche, `y` monte.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Frame {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

/// Place le panneau sous l'icône, sans sortir de la partie visible de l'écran qui la porte.
#[must_use]
pub fn place(icon: Frame, visible: Frame, width: f64, height: f64) -> Frame {
    // Barre de menus masquée : la partie visible monte plus haut que le bas de l'icône.
    let top = icon.y.min(visible.y + visible.height) - GAP;
    let width = width.min(visible.width - 2.0 * MARGIN);
    let height = height.min(top - visible.y - MARGIN);
    let centred = icon.x + (icon.width - width) / 2.0;
    let x = centred.min(visible.x + visible.width - MARGIN - width).max(visible.x + MARGIN);
    Frame { x, y: top - height, width, height }
}

/// Place le panneau près de la zone de notification de Windows, du côté où se trouve la barre des
/// tâches : en bas le plus souvent, parfois en haut ou sur un côté. `work` est l'écran sans elle. Ici
/// l'origine est en haut à gauche et `y` descend ; tout est en pixels, `scale` compris.
#[must_use]
pub fn place_by_taskbar(icon: Frame, work: Frame, width: f64, height: f64, scale: f64) -> Frame {
    let (gap, margin) = (GAP * scale, MARGIN * scale);
    let width = (width * scale).min(work.width - 2.0 * margin);
    let height = (height * scale).min(work.height - 2.0 * margin);
    let within = |at: f64, start: f64, room: f64, size: f64| {
        at.min(start + room - margin - size).max(start + margin)
    };
    let centre = (icon.x + icon.width / 2.0, icon.y + icon.height / 2.0);
    let beside = centre.0 < work.x || centre.0 > work.x + work.width;
    let (x, y) = if beside {
        (centre.0, centre.1 - height / 2.0)
    } else if centre.1 < work.y {
        (centre.0 - width / 2.0, icon.y + icon.height + gap)
    } else {
        // Icône rangée derrière la flèche : elle est dans l'écran, le panneau reste au-dessus.
        (centre.0 - width / 2.0, icon.y - gap - height)
    };
    Frame {
        x: within(x, work.x, work.width, width),
        y: within(y, work.y, work.height, height),
        width,
        height,
    }
}

/// Fenêtres à l'écoute, une par nom. Une page rechargée remplace la précédente.
#[derive(Debug)]
pub struct Listeners<T>(BTreeMap<String, T>);

impl<T> Default for Listeners<T> {
    fn default() -> Self {
        Self(BTreeMap::new())
    }
}

impl<T> Listeners<T> {
    pub fn set(&mut self, window: &str, listener: T) {
        self.0.insert(window.to_owned(), listener);
    }

    /// Ceux à qui un événement s'adresse. Ce que dit le cœur va à toutes les fenêtres ; les gestes du
    /// menu à la grande seule ; l'état du panneau au panneau seul.
    pub fn audience<'a>(&'a self, event: &Value) -> impl Iterator<Item = &'a T> {
        let only = match event["type"].as_str() {
            Some("open" | "menu" | "window") => Some(MAIN),
            Some("panel") => Some(PANEL),
            _ => None,
        };
        let heard = move |(window, _): &(&String, &T)| only.is_none_or(|only| *window == only);
        self.0.iter().filter(heard).map(|(_, listener)| listener)
    }
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::*;

    const SCREEN: Frame = Frame { x: 0.0, y: 0.0, width: 1440.0, height: 875.0 };

    fn icon(x: f64, y: f64) -> Frame {
        Frame { x, y, width: 30.0, height: 24.0 }
    }

    #[test]
    fn the_panel_hangs_under_the_icon_and_stays_on_its_screen() {
        let middle = place(icon(700.0, 876.0), SCREEN, 400.0, 580.0);
        assert_eq!(middle, Frame { x: 515.0, y: 289.0, width: 400.0, height: 580.0 });
        // Contre le bord droit, puis contre le bord gauche.
        assert_eq!(place(icon(1420.0, 876.0), SCREEN, 400.0, 580.0).x, 1032.0);
        assert_eq!(place(icon(2.0, 876.0), SCREEN, 400.0, 580.0).x, 8.0);
        // Deuxième écran, à gauche et plus bas que le premier.
        let other = Frame { x: -1280.0, y: -200.0, width: 1280.0, height: 775.0 };
        let placed = place(icon(-60.0, 576.0), other, 400.0, 580.0);
        assert_eq!((placed.x, placed.y + placed.height), (-408.0, 569.0));
        assert!(placed.y >= other.y);
    }

    #[test]
    fn a_small_or_full_screen_shortens_the_panel() {
        let low = Frame { x: 0.0, y: 0.0, width: 360.0, height: 500.0 };
        let placed = place(icon(100.0, 501.0), low, 400.0, 580.0);
        assert_eq!(placed, Frame { x: 8.0, y: 8.0, width: 344.0, height: 486.0 });
        // Barre masquée : l'icône est au-dessus de la partie visible, le panneau n'y monte pas.
        let tall = place(icon(700.0, 900.0), SCREEN, 400.0, 580.0);
        assert!(tall.y + tall.height <= SCREEN.height);
    }

    #[test]
    fn on_windows_the_panel_follows_the_taskbar_and_the_scale() {
        let icon = |x: f64, y: f64| Frame { x, y, width: 24.0, height: 24.0 };
        // Barre en bas, icône près du coin droit.
        let below = Frame { x: 0.0, y: 0.0, width: 1920.0, height: 1032.0 };
        let placed = place_by_taskbar(icon(1700.0, 1044.0), below, 400.0, 580.0, 1.0);
        assert_eq!(placed, Frame { x: 1512.0, y: 444.0, width: 400.0, height: 580.0 });
        // Barre en haut, puis à gauche, puis à droite.
        let above = Frame { y: 48.0, ..below };
        assert_eq!(place_by_taskbar(icon(900.0, 12.0), above, 400.0, 580.0, 1.0).y, 56.0);
        let left = Frame { x: 60.0, y: 0.0, width: 1860.0, height: 1080.0 };
        let placed = place_by_taskbar(icon(18.0, 1000.0), left, 400.0, 580.0, 1.0);
        assert_eq!((placed.x, placed.y), (68.0, 492.0));
        let right = Frame { x: 0.0, y: 0.0, width: 1860.0, height: 1080.0 };
        assert_eq!(place_by_taskbar(icon(1880.0, 1000.0), right, 400.0, 580.0, 1.0).x, 1452.0);
        // Écran à 150 % : la place est en pixels, la taille suit.
        let dense = Frame { x: 0.0, y: 0.0, width: 2880.0, height: 1548.0 };
        let placed = place_by_taskbar(icon(2700.0, 1560.0), dense, 400.0, 580.0, 1.5);
        assert_eq!(placed, Frame { x: 2268.0, y: 666.0, width: 600.0, height: 870.0 });
        // Petit écran : le panneau raccourcit et ne sort pas.
        let small = Frame { x: 0.0, y: 0.0, width: 380.0, height: 500.0 };
        let placed = place_by_taskbar(icon(300.0, 510.0), small, 400.0, 580.0, 1.0);
        assert_eq!(placed, Frame { x: 8.0, y: 8.0, width: 364.0, height: 484.0 });
    }

    #[test]
    fn core_events_reach_every_window_and_menu_gestures_only_the_main_one() {
        let mut listeners = Listeners::default();
        listeners.set(MAIN, 1);
        listeners.set(PANEL, 2);
        listeners.set(MAIN, 3);
        let heard = |kind: &str| -> Vec<i32> {
            listeners.audience(&json!({ "type": kind })).copied().collect()
        };
        assert_eq!(heard("agent"), [3, 2]);
        assert_eq!(heard("link"), [3, 2]);
        assert_eq!(heard("open"), [3]);
        assert_eq!(heard("menu"), [3]);
        assert_eq!(heard("panel"), [2]);
    }
}
