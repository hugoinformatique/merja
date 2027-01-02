# Piloter l'agent depuis un autre programme

[English](../en/driving.md) · [Index](README.md) · [L'agent](agent.md) · [Contrat](../../api/openapi.json)

Un programme installé sur le même serveur, sous le même utilisateur, passe par la socket locale, sans jeton :

```bash
merja() { curl -s --unix-socket ~/.local/state/merja/agent.sock -H 'content-type: application/json' "$@"; }
merja http://merja/v1/health
```

## Savoir ce que l'agent sait faire

`/v1` ne fait que s'enrichir. Avant d'utiliser une nouveauté, cherchez son nom dans `capabilities` de `/v1/health` : un agent plus
ancien ignore un champ qu'il ne connaît pas, sans le dire.

| Capacité | Ce qu'elle annonce |
|---|---|
| `sessions.prompt` | `prompt` à l'ouverture d'une session |
| `sessions.permission_mode` | `permission_mode` à l'ouverture, puis dans `Session` |
| `sessions.model` | `model` et `effort`, demandés puis réels |
| `sessions.agent` | `Session.agent` : l'agent IA qui tient le terminal, même lancé à la main |
| `sessions.tool_left` | `Session.tool_left` : l'outil est quitté, il ne reste que le shell |
| `sessions.waiting_kind` | `waiting_kind` et `waiting_since_ms` |
| `sessions.title` | `title` pour toutes les sessions, retour au titre automatique |
| `sessions.advice` | `POST /v1/launch-options`, et `model`, `effort` pour les tâches programmées et les tickets |
| `sessions.effort` | `GET` et `POST /v1/sessions/{id}/effort` |
| `sessions.screen` | `GET /v1/sessions/{id}/screen` |
| `sessions.input` | `POST /v1/sessions/{id}/input` |
| `sessions.size` | `min_cols`, `min_rows`, et taille rendue quand un petit écran s'en va |
| `sessions.files` | fichiers joints de tout type |
| `files.pdf_text` | texte des PDF joints, et `text` dans la réponse à leur envoi |
| `chat.visitors` | conversation d'un agent lancé hors de Merja |
| `chat.assistants` | conversation de Mistral Vibe et de Gemini |
| `chat.terminal` | `ChatRequest.terminal` : demande à régler dans le terminal |
| `events.session` | la session modifiée est dans l'événement |
| `projects.copies.base` | branche de départ d'une copie |
| `projects.copies.guard` | une copie où un programme tourne n'est pas supprimée |
| `projects.worktrees` | tous les worktrees d'un projet |
| `projects.labels` | nom et note d'un worktree, couleur d'un projet |
| `sessions.waits` | attentes, commande `merja` et ses outils |
| `sessions.recap` | reprise d'une conversation et `continues` |
| `sessions.topic` | changement de sujet signalé par l'outil |
| `sessions.proofs` | preuve de fin : ce qui a tourné depuis la dernière modification |
| `projects.weight` | poids de départ d'une session dans un projet, et ce qui y est coupé |
| `captures` | captures d'écran lues en plus petit par l'IA : `GET` et `PUT /v1/tools/captures`, `{"enabled": true}` |
| `usage.limits` | limites Claude relevées sans session ouverte |
| `accounts.rename` | nom d'un compte |
| `push.relay` | `relay` dans l'inscription d'un iPhone : un serveur sans clé d'Apple passe par le relais |
| `agent.rollback` | versions de l'agent, retour à la précédente |
| `agent.release` | version publiée de l'agent, qu'il va chercher et installe lui-même |
| `language` | réponses dans la langue d'`Accept-Language` : `fr` ou `en` |

## Dans quelle langue l'agent répond

L'en-tête `Accept-Language` d'une requête choisit la langue de sa réponse : le français pour `fr`, l'anglais pour toute autre langue.
Sans cet en-tête, et pour ce que l'agent écrit plus tard (un avis dans une conversation, les consignes d'une équipe), c'est la langue de la
dernière app qui a agi, ou le français si aucune ne s'est annoncée. Les codes d'erreur ne se traduisent pas.

## Ouvrir une session

```bash
merja http://merja/v1/sessions -d '{
  "kind": "claude", "cwd": "~/projets/site", "account_id": "claude",
  "prompt": "Corrige le formulaire de contact",
  "permission_mode": "auto", "model": "sonnet", "effort": "medium",
  "min_cols": 100, "min_rows": 30
}'
```

`kind` vaut `claude`, `codex`, `shell`, ou `assistant` avec `"assistant": "vibe"`, `"gemini"`…

La première demande entre dans les demandes à la suite et part dès que l'outil est prêt. Elle n'apparaît ni dans les journaux
de l'agent ni dans la liste des processus. Tant qu'elle attend, elle est gardée dans `queue.json`, lisible par l'utilisateur seul. Un
outil dont Merja ne lit pas la conversation la reçoit quand son écran s'est posé. Une session `shell` la refuse
(`prompt_unavailable`).

| `permission_mode` | Claude Code | Codex | Gemini | Mistral Vibe |
|---|---|---|---|---|
| absent | réglage de l'outil | réglage de l'outil | réglage de l'outil | réglage de l'outil |
| `default` | `--permission-mode default` | `--ask-for-approval on-request --sandbox workspace-write` | `--approval-mode default` | `--approval-policy ask` |
| `accept_edits` | `acceptEdits` | refusé | `auto_edit` | `accept-edits` |
| `auto` | `auto` | `--approve-for-me`, sinon comme `default` | `auto_edit`, le plus proche | `smart-approve` |
| `plan` | `plan` | refusé | `plan` | refusé |
| `bypass` | `--dangerously-skip-permissions` | `--dangerously-bypass-approvals-and-sandbox` | `yolo` | `auto-approve` |

Avant sa version 3, Vibe reçoit `--agent` au lieu de `--approval-policy`. Le mode, le modèle et l'effort sont gardés à la
réouverture ; `Session` montre ensuite ce que l'outil utilise vraiment. Vibe reprend une conversation avec son propre modèle.

### Modèles et effort conseillé

```bash
merja http://merja/v1/launch-options -d '{ "kind": "claude", "cwd": "~/projets/site", "text": "Il y a un bug dans le panier" }'
```

```json
{
  "models": [{ "id": "opus", "name": "Opus", "description": "…", "older": false }],
  "model": "opus",
  "effort": {
    "levels": [{ "id": "low", "step": "light" }, { "id": "medium", "step": "medium" }, { "id": "high", "step": "strong" }],
    "current": "medium",
    "saved": null,
    "advice": { "level": "high", "reason": "bug" },
    "chosen": { "level": "high", "from": "advice" }
  }
}
```

La demande accepte aussi `assistant`, `account_id` et `model`. `models` est vide quand l'outil ne les donne pas, `effort` vaut
`null` quand il n'a pas ce réglage ou que rien n'en est connu. Un outil qui ne répond pas en 20 secondes ne provoque pas d'erreur.
La lecture de l'outil est gardée 5 minutes. `text` n'est ni gardé ni journalisé : le conseil vient de ses mots, sans IA ni réseau.

Un niveau enregistré par l'utilisateur dans l'outil (`saved`) reste choisi ; le conseil s'affiche à côté sans le remplacer.
N'envoyez `effort` à l'ouverture que si l'utilisateur a touché un niveau ou si `chosen.from` vaut `advice`.

`step` vaut `off`, `light`, `medium`, `strong`, `stronger`, `max` ou `null`. `reason` vaut `small_change`, `draft`, `question`,
`feature`, `bug`, `edge_cases`, `refactor`, `tests`, `design`, `security`, `performance` ou `large`.

### Changer d'effort en cours de session

`GET /v1/sessions/{id}/effort` rend `levels`, `current`, `cache` (`kept`, `lost` ou `unknown` : ce que devient la conversation
déjà lue par le modèle) et `scope` (`session`, ou `default` quand le changement devient aussi le réglage par défaut de l'outil).
`POST` sur la même route avec `{ "level": "low", "as_default": false }` répond 204.

| Outil | Comment |
|---|---|
| Claude Code | le curseur de `/effort`, pour la session seulement, relu à l'écran à chaque étape |
| Codex | avec le prochain message envoyé par le chat ; ce qui est tapé au terminal ne le prend pas avant |
| Mistral Vibe | `/thinking`, seulement avec `as_default: true` |

| Refus | Quand |
|---|---|
| `effort_unavailable` | outil sans ce réglage, agent lancé hors de Merja, Codex sans service |
| `invalid_effort` | niveau hors de `levels` |
| `session_busy` | l'outil travaille ou attend une réponse |
| `effort_needs_default` | Mistral Vibe sans `as_default: true` |
| `effort_unchanged_screen` | écran inattendu ou brouillon dans la saisie ; si une commande était partie, Échap est envoyé |

`session_interrupted` et `tool_closed` valent comme ailleurs.

## Suivre une session

- `agent` dit quel outil tient le terminal : `tool`, `name`, `account_id`, `config_dir`, `conversation_id` et `chat`. `kind` ne change
  jamais : une session `shell` où tourne Claude Code reste `shell`.
- `agent.chat` : `available` ; `pending`, rien n'est encore écrit ; `ambiguous`, plusieurs conversations sont possibles et Merja ne
  devine pas ; `unsupported`, l'outil n'a pas de journal lisible.
- `working`, `waiting`, `waiting_kind` (`question`, `permission`, `startup`) et `waiting_since_ms`.
- `tool_left` : ne rien envoyer, le shell exécuterait le texte.

`GET /v1/events` (WebSocket) envoie `{"type":"changed","topic":"sessions","id":"…","session":{…}}`, ou `"gone": true` si elle n'existe
plus. `resync` demande de tout relire.

## Lire et écrire dans le terminal

```bash
merja "http://merja/v1/sessions/$ID/screen?colors=true&history=200"
merja "http://merja/v1/sessions/$ID/input" -d '{"steps": [
  {"type": "text", "text": "première ligne\nseconde ligne"},
  {"type": "key", "key": "Enter"}
]}'
```

- `position` avance à chaque sortie : le même nombre veut dire que rien n'a bougé.
- Un texte de plusieurs lignes est collé d'un bloc, jamais exécuté ligne par ligne si le programme accepte les collages.
- Touches : `Enter`, `Escape`, `Tab`, `Shift-Tab`, `Up`, `Down`, `Left`, `Right`, `Home`, `End`, `PageUp`, `PageDown`, `Space`,
  `Backspace`, `Delete`, `Ctrl-` suivi d'une lettre. Une touche inconnue refuse toute la demande avant la première frappe.
- Deux saisies ne se mélangent pas. 200 étapes et 100 Ko au plus.
- Pour un message à l'agent, préférez `POST …/chat/messages` : il refuse quand une question attend.

Un téléphone ne rétrécit plus le terminal pour les autres : la taille d'avant revient quand il part. `PUT …/size` fixe en plus
un minimum.

## Conversation et demandes

`GET /v1/sessions/{id}/chat` marche pour Claude Code, Codex, Mistral Vibe et Gemini, lancés par Merja ou non. Un agent
lancé hors de Merja n'a pas ses hooks : son état vient de ce qu'il note de lui-même, ses demandes de son journal et de son écran, et les
réponses passent par le clavier après relecture de l'écran.

`terminal: true` sur une demande veut dire que Merja ne sait pas y répondre : montrez-la avec un accès au terminal.
`POST …/chat/requests/{demande}` répond alors `terminal_only`.

Les points de retour et le changement de compte restent réservés aux sessions ouvertes par Merja.

## Attendre sans boucle

Une session dit ce qu'elle attend, finit son tour, et Merja lui écrit. Capacité `sessions.waits`.

```bash
merja http://merja/v1/sessions/$ID/waits -d '{"event": "checks", "target": "12", "minutes": 90}'
merja http://merja/v1/sessions/$ID/waits
merja -X DELETE http://merja/v1/sessions/$ID/waits/$ATTENTE
```

| `event` | `target` | Fini quand |
|---|---|---|
| `checks` | numéro de la PR du dépôt du dossier | les workflows entiers sont finis, et il existe au moins un contrôle ; ou la PR est fusionnée ou fermée |
| `port` | port | `127.0.0.1` accepte une connexion |
| `session` | nom ou identifiant d'une autre session | elle a rendu la main, a été fermée ou est interrompue |
| `command` | identifiant d'un lancement de `via-merja` | la commande est terminée |

`minutes` : 60 par défaut, 720 au plus. `note` : 100 caractères rappelés dans l'avis. La réponse porte `wait`, ou `result` si
c'était déjà fait : rien n'est alors enregistré. Pour une PR ouverte, la réponse n'est jamais immédiate. 10 attentes par session (`waits_full`). Sans `gh` utilisable, `checks` est refusé
à la demande.

L'avis arrive par les demandes à la suite, au plus une fois, même après un redémarrage de l'agent. Une session qui attend compte
dans `Session.waits` : elle reste « au travail » et n'est pas annoncée terminée. Les attentes partent avec la session. L'événement
`chat` de la session demande de relire la liste.

Dans les sessions d'outils que Merja ouvre, deux commandes sont en tête du PATH (la session seule, pas le shell qui reste après
l'outil) :

```
merja wait checks 12 | port 3000 | session nom  [--minutes N]
merja cancel ID
via-merja commande args…          sortie abrégée, code conservé
via-merja --later commande args…  Merja écrit à la fin
```

`merja` ne lance jamais rien : l'autoriser une fois pour toutes n'ouvre aucune commande. `via-merja` lance la commande sans shell et
sort avec son code (signal : 128 + n). Au-delà de 4 000 caractères, il montre le code, la durée, les lignes d'erreur, la fin et le chemin
du journal, gardé 7 jours. Sortie et erreurs y sont réunies sur la sortie
standard. Une autorisation durable n'est jamais proposée pour une commande qui passe par `via-merja`.

Claude Code et Codex reçoivent aussi le serveur MCP `merja` (`notify_when`, `cancel_notice`). Gemini et Mistral Vibe reçoivent une
courte note à la fin du premier message, retirée du fil. Le bac à sable de Codex refuse la socket : la commande dépose alors sa
demande dans un dossier propre à la session, sous `/tmp`, et `via-merja --later` reste au premier plan.

## Reprise dans une nouvelle session

Capacité `sessions.recap`.

```bash
merja http://merja/v1/sessions/$ID/recap -d '{"source": null}'
merja http://merja/v1/sessions/$ID/recap
merja -X DELETE http://merja/v1/sessions/$ID/recap
```

`state` vaut `none`, `writing`, `ready` ou `failed`. Avec `source` à `agent`, Merja met une courte demande dans la file
(marquée `recap` ; la retirer annule la reprise) et lit la réponse une fois l'outil au repos. Avec `merja`, il l'écrit
sans IA : demandes, dernière réponse, fichiers modifiés, dossier, branche. `null` laisse choisir. Si l'outil ne peut pas
répondre, ou n'a rien rendu 3 minutes après l'envoi, la reprise de Merja la remplace et `source` le dit.

`continues` à la création d'une session désigne celle qu'elle continue : la reprise de l'origine est alors effacée.

## Changement de sujet

Capacité `sessions.topic`. Claude et Codex ont l'outil `new_topic`, les autres la commande `merja topic <<'FIN'` : une
ligne de titre, puis la demande, que le shell n'interprète pas. Merja décide seul d'afficher la carte : contexte d'au
moins 100 000 tokens et deux fois celui de la première réponse (contexte inconnu : au moins 6 demandes), ni titre déjà refusé ni deux refus,
ni équipe ni tâche programmée, et au moins 6 demandes depuis le dernier `stay`. Un rappel accompagne chaque demande pour laquelle la
carte serait montrée : par son hook pour Claude Code, à la fin du message et retiré du fil pour les autres.

```bash
merja http://merja/v1/sessions/$ID/topic
merja http://merja/v1/sessions/$ID/topic -d '{"action": "open"}'
```

`open` ouvre une session neuve (même outil, dossier, compte et mode) avec la demande, `stay` fait traiter la demande
ici, `close` retire la carte. Écrire autre chose dans la session la retire aussi. `Session.waiting` n'est pas touché.

## Preuve de fin

Capacité `sessions.proofs`. Ce qui a vraiment tourné depuis la dernière modification du code, lu dans la conversation
et jamais dans ce que l'outil affirme. Merja n'exécute aucun contrôle.

```bash
merja http://merja/v1/sessions/$ID/proofs
merja -X POST http://merja/v1/sessions/$ID/proofs/run
```

La lecture rend `changed_at_ms` et une liste `items`, un élément par genre (`tests`, `types`, `lint`, `build`) avec
`state`, `label` (la commande), `at_ms`, `passed`, `failed`, `skipped` (`null` si la sortie ne les dit pas) et `partial`
(une partie seulement : un fichier, un filtre, un paquet). La liste est vide tant que l'outil travaille, si la session n'a
pas modifié de code, ou pour un outil sans conversation. L'événement `changed` de sujet `chat` invite à relire.

| `state` | sens |
|---|---|
| `passed` | lancé après la dernière modification, avec pour lui-même le code de sortie 0 |
| `failed` | code non nul qui est le sien, ou échecs annoncés dans la sortie |
| `stale` | le code a été modifié depuis |
| `not_run` | le projet le déclare (`package.json`, `Cargo.toml`, `pyproject.toml`, `go.mod`), rien ne l'a lancé |
| `unconfirmed` | lancé, sans preuve : sortie filtrée sans `pipefail`, suivi de `;`, `\|\| true` ou `&`, arrière-plan, interruption, aucun test exécuté, date ou dossier inconnu ; ou un script au nom parlant (`devcheck`, `./scripts/test.sh`) ou un sous-agent a peut-être fait ce contrôle |
| `running` | encore en cours |

`run` met dans la file une demande qui nomme les contrôles pas lancés, dépassés ou non confirmés, et rend la file.
`nothing_to_run` (409) s'il n'y en a pas, `chat_unavailable` (404) pour une session sans conversation.

Le dépôt jugé est celui que l'outil a modifié en dernier, même si la session a commencé ailleurs : un worktree compte pour
lui-même. Des contrôles lancés dans un autre dépôt sont ignorés. Si plusieurs dépôts ont changé, un succès est `partial`.

Limites : les commandes lancées par un sous-agent ne sont pas lues ; ce que fait un script au nom inconnu (`./check.sh`,
`npm run check`) n'est pas deviné ; hors d'un dépôt Git, ou au-delà de 20 000 fichiers, rien n'est dit réussi.

## Poids de départ

Capacité `projects.weight`. Ce que pèse une session avant tout travail, par outil, compte et projet. Aucun modèle n'est appelé.

```bash
merja "http://merja/v1/projects/$ID/weight?tool=claude&account_id=claude"           # dernière mesure
merja -X POST "http://merja/v1/projects/$ID/weight?tool=claude&account_id=claude"   # mesurer
merja -X PUT http://merja/v1/projects/$ID/cuts -d '{"tool": "claude", "account_id": "claude", "mcp": ["figma"], "skills": []}'
```

`tool` : `claude`, `codex` ou l'identifiant d'un outil dont `weighs` est vrai dans `/v1/assistants`. Sans `account_id`, le compte
d'origine. La mesure se fait en fond : `state` vaut `measuring`, puis un événement `projects` invite à relire.

| `state` | sens |
|---|---|
| `ready` | mesuré |
| `measuring` | mesure en cours |
| `missing` | jamais mesuré, sans résultat, ou une coupure a changé depuis : `total` est alors `null` |
| `needs_session` | cet outil ne le dit qu'après une session dans ce projet |
| `unavailable` | cet outil ne le dit pas |

`total` et chaque `amount` portent `tokens` et `source` (`measured` ou `estimated`) ; `null` veut dire inconnu. `first` est la première
réponse de la dernière session. `parts` détaille `system`, `tools`, `instructions`, `skills`, `mcp` et `other`, avec leurs éléments :
`can_cut`, `off`, `used` (sessions qui s'en sont servies, parmi `sessions`) et `advice` (`never_used`, `duplicate`).

`cuts` remplace toute la liste de cet outil dans ce projet ; une liste vide rétablit tout. Il lance une nouvelle mesure et vaut pour les
sessions ouvertes ou rouvertes ensuite. `cannot_cut` (422) si l'outil ne sait pas le faire.

## Copies et worktrees

```bash
merja http://merja/v1/sessions -d '{"kind": "claude", "cwd": "~/projets/site", "copy": {"name": "contact", "fresh": true}}'
```

- `fresh` : branche neuve, partie de la branche principale du dépôt distant, relue juste avant. `base` choisit une autre
  branche. Une branche ou un dossier qui existe déjà est refusé : `branch_exists`, `folder_exists`.
- Sans `fresh` ni `base`, le comportement d'avant est gardé : départ du dernier commit local, branche du même nom reprise.
- `GET /v1/projects/{id}/worktrees` liste tous les worktrees Git, même créés ailleurs : branche, pull request, dernière activité,
  sessions ouvertes. `pulls_known: false` : GitHub n'a pas répondu, l'absence de pull request ne prouve rien.
- `PUT …/worktrees/label?path=` : `{"name", "note"}`. `PUT /v1/projects/{id}/color` : `{"color"}`. `null` efface.
  Le nom et la note sont remplacés ensemble : renvoyez celui que vous ne changez pas. Les apps montrent ce nom et suivent
  l'événement `projects`.
- Supprimer une copie est refusé si un programme y travaille, même lancé hors de Merja (`copy_has_processes`).

## Comptes et limites

`POST /v1/usage/limits` demande ses limites à chaque compte Claude par `claude -p /usage`, sans ouvrir de session, et répond aussitôt.
L'événement `usage` annonce les chiffres, lus dans `GET /v1/usage`. Un relevé de moins de cinq minutes n'est pas refait. Entre ce relevé
et la ligne d'état d'une session, le plus récent gagne. `model_limits` porte les limites propres à un modèle.

`GET /v1/accounts` liste dans `detected` les comptes trouvés dans le home : renvoyer l'un d'eux tel quel à `POST /v1/accounts`
l'ajoute.

## Fichiers joints

```bash
curl -s --unix-socket ~/.local/state/merja/agent.sock --data-binary @devis.pdf \
  -H 'content-type: application/octet-stream' "http://merja/v1/sessions/$ID/files?name=devis.pdf"
merja "http://merja/v1/sessions/$ID/chat/messages" -d '{"text": "Relis ce devis", "files": ["<id>"]}'
```

100 Mo par fichier, dix par message, 1 Go par session. Ils sont effacés à la fermeture de la session, au plus tard après sept jours.

Un PDF est reconnu à son contenu, quel que soit son nom. L'agent en tire le texte, page par page, dans `<nom>.md` à côté de l'original,
et le message cite ce fichier puis l'original, suivi de « (original, seulement si le texte ne suffit pas) ». La réponse à l'envoi porte `text` : `extracted`, ou `missing` (scan, mot de passe, fichier
abîmé, lecture trop longue) ; le champ est absent pour un autre fichier, ou tant que la lecture n'est pas finie. L'envoi l'attend 2 s au
plus, le départ du message 10 s au plus, puis part avec l'original seul. Sans texte, le chemin est
suivi de « (aucun texte à extraire, à ouvrir tel quel) ». Le
`.md` est coupé à 2 Mo, compte dans le total de la session et s'efface avec l'original. Aucune reconnaissance de caractères, aucune image
décrite.

## Version de l'agent

L'agent n'est jamais remplacé sans accord. `merja-agent install` refuse si une autre version est en place
(`agent_version_differs`) ; `--replace` donne l'accord. `GET /v1/agent/versions` donne la version en service et la précédente,
`POST /v1/agent/rollback` y revient sous la même surveillance qu'une mise à jour. Les apps 0.5 et antérieures gardent leur ancien
installateur, qui ne demande pas.

## Pas encore prouvé

- Gemini face à un vrai compte : l'ouverture et la demande de connexion sont vérifiées, la conversation ne l'est que sur des
  journaux enregistrés.
- Codex : passer par `/resume` à une conversation déjà chargée par une autre session ne se voit qu'au premier message.
