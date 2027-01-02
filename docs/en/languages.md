# Languages

[Français](../fr/langues.md) · [Index](README.md)

Merja speaks French and English. French is written first; every other language must provide the same entries.

## Which language is shown

- **Mac and Windows**: the system's language. **Settings → Language** changes it, menus included.
- **iPhone, iPad, Apple Watch**: the device's language. iOS lets you change it for Merja alone, in its own settings.
- A system in neither French nor English gets English.

## Where the words are

| Part | Files |
| --- | --- |
| Mac and Windows | `apps/desktop/src/lib/fr`, `apps/desktop/src/lib/en` |
| Menus and menu bar icon | `apps/desktop/src-tauri/src/words.rs`, `locales/` for the microphone |
| iPhone, widgets, watch | `tr("…")` in the code; translations in `apps/ios/MerjaKit/Sources/MerjaKit/Resources` |
| What iOS reads itself: Siri, permissions, notification fallbacks | `.xcstrings` catalogs |

Never write a sentence in a component. Never build one by gluing pieces together: word order changes between languages,
so the whole sentence goes in the catalog, as a function when it takes a value. Plurals belong to each language.

Some words are not interface and must not change: what the agent writes in a file or a conversation, and what an older
version reads back.

## Writing in English

- Address the reader as "you". Short sentences, plain words, no jargon the French does not have.
- Say what happened, then what to do. Never soften or add a fact: the English says what the French says.
- Buttons start with a verb: "Add a server". Sentence case everywhere, except Mac menus, which use title case.
- No full stop in titles and buttons. No em dash. No exclamation mark. American spelling. Curly quotes and apostrophes.
- "Sign in" for accounts, "connect" for servers. "Can't" and "don't" are fine, "we" is not: Merja is "Merja".

## Glossary

| French | English |
| --- | --- |
| À répondre, réponse attendue | Needs an answer |
| Au travail, travaille | Working |
| Terminé | Done |
| Au repos | Idle |
| Interrompue | Interrupted |
| Hors ligne, liaison | Offline, connection |
| Demande (à une IA) | Request |
| Demandes enregistrées | Saved requests |
| À la suite, mettre à la suite | Up next, add to up next |
| Reprendra seul | Will resume by itself |
| Continuer dans une nouvelle session | Carry on in a new session |
| La reprise (texte) | Recap |
| Retour en arrière | Rewind |
| Revenir à cet état | Restore this state |
| Relire et enregistrer | Review and commit |
| Enregistrer (Git) | Commit |
| Relecture (GitHub) | Review |
| Tickets | Issues |
| Fusionner | Merge |
| Contrôles | Checks |
| Dans une copie | In a copy |
| En équipe | As a team |
| Agent responsable, membre | Lead agent, member |
| Tâches programmées | Scheduled tasks |
| Résumé du jour | Daily summary |
| Mains libres | Hands-free |
| Dictée, dicter | Dictation, dictate |
| Consommation | Usage |
| Limite de 5 heures, de la semaine | 5-hour limit, weekly limit |
| Compte | Account |
| Outil IA | AI tool |
| Réflexion, effort | Reasoning, effort |
| Mode (chat) | Mode |
| Consignes | Instructions |
| Skills | Skills |
| Apps en développement | Apps in development |
| État des services | Service status |
| Protection du serveur | Server protection |
| Appareils reliés | Connected devices |
| Dossier, projet | Folder, project |
| Sous-agent | Subagent |
| Nouveautés | What's new |
| Réglages | Settings |
| le Trousseau, le Gestionnaire d'identification | Keychain, Credential Manager |
| barre de menus, zone de notification | menu bar, notification area |
