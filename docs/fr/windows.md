# L'app Windows

[English](../en/windows.md) · [Index](README.md) · [L'app](app.md)

C'est la même app que sur le Mac, avec le même cœur et la même interface. Tout ce que décrit [la page de l'app](app.md) vaut aussi
ici, sauf ce qui suit. Elle est nouvelle : [ce qui n'est pas encore vérifié](#pas-encore-vérifié).

Il faut Windows 10 ou 11 en 64 bits et un serveur Linux joignable en SSH. WebView2, qui affiche l'interface, est déjà dans
Windows 11 ; l'installateur le télécharge s'il manque.

## Installer

L'installateur `Merja_…_x64-setup.exe`, à prendre dans les [Releases](../../../../releases), range l'app dans votre dossier personnel, sans droits d'administrateur. Il n'a pas de
certificat Microsoft : Windows peut afficher « Windows a protégé votre ordinateur ». Cliquez alors sur « Informations
complémentaires », puis « Exécuter quand même ».

## Ce qui change

| Sujet | Sur Windows |
|---|---|
| Raccourcis | Ctrl+Maj à la place de ⌘ : Ctrl+Maj+K, Ctrl+Maj+N… Ctrl seul reste au terminal. Mettre un message à la suite : Ctrl+Entrée |
| Chercher dans les conversations | par la palette, Ctrl+Maj+K : il n'y a pas d'équivalent de ⌘⇧F |
| Copier dans le terminal | Ctrl+C s'il y a une sélection, sinon la touche interrompt le programme ; Ctrl+Maj+C ne fait que copier |
| Coller dans le terminal | Ctrl+V ou Ctrl+Maj+V, images comprises |
| Icône | dans la zone de notification. Windows la range d'abord derrière la flèche ^ : faites-la glisser sur la barre des tâches pour la garder en vue |
| Clic droit sur l'icône | ouvrir, réglages, rechercher une mise à jour, quitter |
| Fermer la fenêtre | Merja continue près de l'horloge. Relancer l'app ramène la fenêtre |
| Mise à jour automatique | téléchargée en arrière-plan, puis installée quand vous choisissez « Relancer maintenant » ou quittez l'app : l'installateur doit la fermer |
| Dictée | le micro s'ouvre quand vous choisissez « Dicter ». S'il reste muet, voir Paramètres de Windows, Confidentialité, Microphone |
| Clés SSH essayées, onglet « Clé SSH » | celles de l'agent OpenSSH de Windows, de Pageant (PuTTY), puis du dossier `.ssh` |

## Ce que l'app garde sur le PC

| Donnée | Emplacement |
|---|---|
| Clé SSH dédiée, jeton de l'agent, identités attendues du serveur | Gestionnaire d'identification de Windows, sur ce PC seulement |
| Adresse, utilisateur, empreintes, réglages | `%LOCALAPPDATA%\fr.hugoinformatique.merja` |
| Mot de passe du serveur | nulle part |

## Compiler

Sur un PC avec Node.js 22, Rust et les outils de compilation C++ de Visual Studio, les deux agents Linux étant dans
`dist/agent/` :

```bash
cd apps/desktop
npm ci
AWS_LC_SYS_PREBUILT_NASM=1 npx tauri build --bundles nsis   # dans Git Bash
```

Sans PC, `git push origin HEAD:refs/heads/ci/windows` compile l'app et l'essaie sur des Windows de GitHub, captures à l'appui
(`windows.yml`) :

- `scripts/prove-windows.ps1` l'installe, l'ouvre et clique sur son icône, avec l'interface de Windows 10 et celle de Windows 11, à
  100, 125 et 150 % ;
- `apps/desktop/windows` s'en sert face à un vrai Ubuntu dans WSL : configuration, chat, copier et coller, coupure, dictée, clés de
  l'agent OpenSSH et de Pageant, puis passage à la version suivante. Claude Code y est joué par `claude.js`.

## Pas encore vérifié

- L'app utilisée à la main sur un vrai PC, avec un vrai Claude Code ou Codex.
- Le temps d'ouverture sur un vrai PC. Sur la machine de GitHub : 7 à 10 secondes au tout premier lancement, 1 à 3 secondes ensuite.
- Un vrai micro et de vrais haut-parleurs : ces machines n'en ont pas, et la dictée y est essayée avec un micro factice.
- Windows 10 lui-même : c'est Windows Server 2022, qui a la même interface, qui est essayé.
- Plusieurs écrans, et une barre des tâches en haut ou sur un côté.
- Le choix d'une image depuis le panneau, et Tailscale sur Windows.
- Les PC à processeur ARM.
