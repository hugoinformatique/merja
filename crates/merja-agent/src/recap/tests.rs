use crate::language::{Language, speaking};
use serde_json::json;

use super::*;

fn item(order: u64, content: serde_json::Value) -> ChatItem {
    let content = serde_json::from_value(content).unwrap();
    ChatItem { id: order.to_string(), order, at_ms: Some(10_000 + order as i64), content }
}

fn user(order: u64, text: &str) -> ChatItem {
    item(order, json!({ "type": "user", "text": text, "images": 0 }))
}

fn said(order: u64, text: &str) -> ChatItem {
    item(order, json!({ "type": "assistant", "text": text, "streaming": false }))
}

#[test]
fn a_message_that_came_in_between_is_not_the_answer() {
    let items = [
        user(1, REQUEST.fr),
        said(2, "But : les tarifs"),
        user(3, "et le pied ?"),
        said(4, "Fait"),
    ];
    let answer = answer_in(&items, 10_000).unwrap();
    assert_eq!(answer.text.as_deref(), Some("But : les tarifs"));
    assert!(answer.closed);
    // Arrivé avant toute réponse : ce qui suit ne répond pas à la reprise.
    let items = [user(1, REQUEST.fr), user(2, "autre chose"), said(3, "Voilà")];
    let answer = answer_in(&items, 10_000);
    assert_eq!(judge(answer, false, true, false), Verdict::Fallback);
    // Une reprise d'avant n'est pas celle qu'on attend.
    assert_eq!(answer_in(&[user(1, REQUEST.fr), said(2, "vieille")], 60_000), None);
}

#[test]
fn the_answer_is_taken_once_the_turn_is_over() {
    let answer = || answer_in(&[user(1, REQUEST.fr), said(2, "But")], 10_000);
    assert_eq!(judge(answer(), true, false, false), Verdict::Wait);
    assert_eq!(judge(answer(), false, false, false), Verdict::Wait);
    assert_eq!(judge(answer(), false, true, false), Verdict::Ready("But".to_owned()));
    // Passé le délai : ce qui est écrit, sinon la reprise de Merja.
    assert_eq!(judge(answer(), false, false, true), Verdict::Ready("But".to_owned()));
    assert_eq!(judge(answer(), true, false, true), Verdict::Fallback);
    assert_eq!(judge(None, false, true, false), Verdict::Wait);
    assert_eq!(judge(None, false, true, true), Verdict::Fallback);
}

#[test]
fn merja_writes_what_was_asked_and_leaves_its_own_words_out() {
    let edit = json!({ "type": "tool", "name": "Edit", "action": "edit", "state": "done",
        "title": null, "subject": null, "output": null, "output_truncated": false,
        "duration_ms": null, "agent_id": null, "tasks": [], "answers": [],
        "files": [{ "path": "src/a.ts", "added": 1, "removed": 0, "patch": "", "truncated": false }] });
    let items = [
        user(1, "Ajoute les créneaux"),
        said(2, "Je lis"),
        user(3, "deux"),
        user(4, "trois"),
        user(5, "quatre"),
        user(6, "cinq\u{1b}[31m"),
        item(7, edit),
        said(8, "Créneaux ajoutés"),
        user(9, "Merja : le port 3000 répond."),
        user(10, REQUEST.fr),
        said(11, "Ancienne reprise"),
    ];
    let mut parts = Parts::read(&items);
    parts.folder = "/x/atelier".to_owned();
    let text = parts.text();
    assert_eq!(
        text,
        "Reprends ce travail, commencé dans une autre conversation. Vérifie d'abord où il en est \
         dans le dossier.\n\n## Première demande\nAjoute les créneaux\n\n## Dernières demandes\n- trois\n- quatre\n- cinq[31m\n\n\
         ## Dernière réponse\nCréneaux ajoutés\n\n## Fichiers modifiés\n- src/a.ts\n\n## Dossier\n/x/atelier"
    );
    let long = Parts { folder: "é".repeat(30_000), ..Parts::default() }.text();
    assert_eq!(long.chars().count(), MAX_TEXT);
}

/// La demande se retrouve dans le fil, quelle que soit la langue d'aujourd'hui.
#[test]
fn an_english_request_is_found_again() {
    for asked in REQUEST.all() {
        for language in [Language::Fr, Language::En] {
            let items = [user(1, asked), said(2, "Goal: prices")];
            let answer = speaking(language, || answer_in(&items, 10_000)).unwrap();
            assert_eq!(answer.text.as_deref(), Some("Goal: prices"));
        }
    }
    // Un avis de Merja en anglais n'est pas une demande de l'utilisateur.
    let items = [user(1, "Add slots"), user(2, "Merja: port 3000 answers.")];
    let text = speaking(Language::En, || Parts::read(&items).text());
    assert!(text.starts_with("Resume this work") && text.contains("## First request\nAdd slots"));
    assert!(!text.contains("port 3000"), "{text}");
}
