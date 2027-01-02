# Langues

[English](../en/languages.md) · [Index](README.md)

Merja parle français et anglais. Le français s'écrit en premier ; toute autre langue doit fournir les mêmes entrées.

## Quelle langue s'affiche

- **Mac et Windows** : celle du système. **Réglages → Langue** en change, menus compris.
- **iPhone, iPad, Apple Watch** : celle de l'appareil. iOS permet d'en changer pour Merja seule, dans ses propres réglages.
- Un système ni en français ni en anglais affiche l'anglais.

## Où sont les mots

| Partie | Fichiers |
| --- | --- |
| Mac et Windows | `apps/desktop/src/lib/fr`, `apps/desktop/src/lib/en` |
| Menus et icône de la barre de menus | `apps/desktop/src-tauri/src/words.rs`, `locales/` pour le micro |
| iPhone, widgets, montre | `tr("…")` dans le code ; traductions dans `apps/ios/MerjaKit/Sources/MerjaKit/Resources` |
| Ce qu'iOS lit lui-même : Siri, autorisations, textes de secours des notifications | catalogues `.xcstrings` |

Jamais de phrase écrite dans un composant. Jamais de phrase faite de morceaux collés : l'ordre des mots change d'une langue à
l'autre, donc la phrase entière va dans le catalogue, en fonction si elle prend une valeur. Les pluriels appartiennent à chaque langue.

Certains mots ne sont pas de l'interface et ne changent pas : ce que l'agent écrit dans un fichier ou une conversation, et ce qu'une
ancienne version relit.

## Écrire en anglais

- S'adresser au lecteur par « you ». Phrases courtes, mots simples, pas de jargon absent du français.
- Dire ce qui s'est passé, puis quoi faire. Ne rien adoucir ni ajouter : l'anglais dit ce que dit le français.
- Un bouton commence par un verbe : « Add a server ». Une majuscule au premier mot seulement, sauf dans les menus du Mac.
- Ni point dans les titres et les boutons, ni tiret long, ni point d'exclamation. Orthographe américaine, guillemets et apostrophes courbes.
- « Sign in » pour un compte, « connect » pour un serveur. « Can't » et « don't » conviennent, pas « we » : Merja s'appelle « Merja ».

Le glossaire français-anglais est dans [la page anglaise](../en/languages.md#glossary).
