use crate::language::{Language, speaking};
use serde_json::json;

use super::*;
use crate::captures;

fn heavy() -> Situation {
    Situation { context: Some((120_000, 20_000)), requests: 2, ..Situation::default() }
}

#[test]
fn the_card_is_shown_only_when_a_new_session_pays_off() {
    assert!(worth(&heavy()));
    let with = |context| Situation { context, ..heavy() };
    assert!(!worth(&with(Some((99_999, 1_000)))), "contexte trop court");
    assert!(worth(&with(Some((100_000, 50_000)))));
    assert!(!worth(&with(Some((120_000, 60_001)))), "à peine plus qu'au début");
    // Mesure inconnue : les demandes comptent.
    assert!(!worth(&Situation { requests: 5, ..with(None) }));
    assert!(worth(&Situation { requests: 6, ..with(None) }));
    for (why, situation) in [
        ("titre refusé", Situation { refused: true, ..heavy() }),
        ("deux refus", Situation { refusals: 2, ..heavy() }),
        ("carte ouverte", Situation { open: true, ..heavy() }),
        ("message de Merja", Situation { from_merja: true, ..heavy() }),
        ("équipe", Situation { team: true, ..heavy() }),
        ("tâche programmée", Situation { routine: true, ..heavy() }),
        ("sujet gardé ici peu avant", Situation { since_stay: Some(5), ..heavy() }),
    ] {
        assert!(!worth(&situation), "{why}");
    }
    assert!(worth(&Situation { refusals: 1, since_stay: Some(6), ..heavy() }));
}

#[test]
fn titles_are_compared_without_case_accents_or_punctuation() {
    assert_eq!(key("Refonte de l'Été !"), key("refonte de l ete"));
    assert_eq!(key("E\u{301}te\u{301}"), "ete");
    assert_ne!(key("Tarifs"), key("Horaires"));
}

#[test]
fn only_the_user_closes_a_card_by_writing() {
    let user = |at: i64, text: &str| {
        let content = serde_json::from_value(json!({ "type": "user", "text": text, "images": 0 }));
        ChatItem { id: at.to_string(), order: 0, at_ms: Some(at), content: content.unwrap() }
    };
    let items = [user(1, "la demande"), user(9, "Merja : le port répond.")];
    assert!(!moved_on(&items, 5));
    assert!(moved_on(&[user(9, "en fait, autre chose")], 5));
    assert_eq!(requests(&items), (1, true));
    // « Continuer ici » se compte depuis ce choix, sans les avis de Merja.
    let known = Stored { stayed_at_ms: Some(5), ..Stored::default() };
    let mut situation = heavy();
    situation
        .complete(Some(&known), &[user(1, "avant"), user(6, "Merja : fais-le"), user(9, "suite")]);
    assert_eq!(situation.since_stay, Some(1));
}

/// Lu à chaque tour : 120 tokens au plus, à 4 caractères l'un.
#[test]
fn the_tool_stays_small() {
    for language in [Language::Fr, Language::En] {
        speaking(language, || {
            let size = serde_json::to_string(&tool()).unwrap().chars().count();
            assert!(size <= 480, "{size}");
            // Avec les outils d'attente et les consignes, hors équipe : 600 tokens au plus.
            let codex = std::path::Path::new(
                "/home/utilisateur-au-nom-long/.local/state/merja/bin/via-merja",
            );
            let own = serde_json::to_string(&waits::tools()).unwrap().chars().count();
            let shown = serde_json::to_string(&captures::tool()).unwrap().chars().count();
            let guide = waits::codex_guide(codex, captures::GUIDE.now()).chars().count();
            let total = size + own + shown + guide;
            assert!(total <= 2_400, "{total}");
        });
    }
}
