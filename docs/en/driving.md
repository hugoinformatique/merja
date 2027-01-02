# Drive the agent from another program

[Français](../fr/piloter.md) · [Index](README.md) · [The agent](agent.md) · [Contract](../../api/openapi.json)

A program on the same server, under the same user, goes through the local socket, without a token:

```bash
merja() { curl -s --unix-socket ~/.local/state/merja/agent.sock -H 'content-type: application/json' "$@"; }
merja http://merja/v1/health
```

## Know what the agent can do

`/v1` only grows. Before using something new, look for its name in `capabilities` of `/v1/health`: an older agent silently ignores a
field it does not know.

| Capability | What it announces |
|---|---|
| `sessions.prompt` | `prompt` when opening a session |
| `sessions.permission_mode` | `permission_mode` when opening, then in `Session` |
| `sessions.model` | `model` and `effort`, requested then actual |
| `sessions.agent` | `Session.agent`: the AI agent holding the terminal, even when started by hand |
| `sessions.tool_left` | `Session.tool_left`: the tool has exited, only the shell is left |
| `sessions.waiting_kind` | `waiting_kind` and `waiting_since_ms` |
| `sessions.title` | `title` for every session, return to the automatic title |
| `sessions.advice` | `POST /v1/launch-options`, and `model`, `effort` for scheduled tasks and tickets |
| `sessions.effort` | `GET` and `POST /v1/sessions/{id}/effort` |
| `sessions.screen` | `GET /v1/sessions/{id}/screen` |
| `sessions.input` | `POST /v1/sessions/{id}/input` |
| `sessions.size` | `min_cols`, `min_rows`, and the size given back when a small screen leaves |
| `sessions.files` | attached files of any type |
| `files.pdf_text` | text of attached PDFs, and `text` in the answer to their upload |
| `chat.visitors` | conversation of an agent started outside Merja |
| `chat.assistants` | conversation of Mistral Vibe and Gemini |
| `chat.terminal` | `ChatRequest.terminal`: a request to settle in the terminal |
| `events.session` | the changed session is in the event |
| `projects.copies.base` | starting branch of a copy |
| `projects.copies.guard` | a copy where a program is running is not removed |
| `projects.worktrees` | every worktree of a project |
| `projects.labels` | name and note of a worktree, color of a project |
| `sessions.waits` | waits, the `merja` command and its tools |
| `sessions.recap` | recap of a conversation and `continues` |
| `sessions.topic` | change of subject reported by the tool |
| `sessions.proofs` | proof of completion: what ran since the last change |
| `projects.weight` | starting weight of a session in a project, and what is turned off there |
| `captures` | screenshots read smaller by the AI: `GET` and `PUT /v1/tools/captures`, `{"enabled": true}` |
| `usage.limits` | Claude limits read without an open session |
| `accounts.rename` | name of an account |
| `push.relay` | `relay` when an iPhone registers: a server without an Apple key goes through the relay |
| `agent.rollback` | agent versions, return to the previous one |
| `agent.release` | published version of the agent, which it fetches and installs by itself |
| `language` | answers in the language of `Accept-Language`: `fr` or `en` |

## Which language the agent answers in

A request's `Accept-Language` header picks the language of its answer: French for `fr`, English for any other language. Without that
header, and for what the agent writes later (a notice in a conversation, the instructions of a team), it is the language of the last app
that acted, or French if none has said. Error codes are never translated.

## Open a session

```bash
merja http://merja/v1/sessions -d '{
  "kind": "claude", "cwd": "~/projets/site", "account_id": "claude",
  "prompt": "Fix the contact form",
  "permission_mode": "auto", "model": "sonnet", "effort": "medium",
  "min_cols": 100, "min_rows": 30
}'
```

`kind` is `claude`, `codex`, `shell`, or `assistant` with `"assistant": "vibe"`, `"gemini"`…

The first request joins the lined up requests and leaves as soon as the tool is ready. It appears neither in the agent's logs nor in the
process list. While it waits, it is kept in `queue.json`, readable by the user only. A tool whose conversation Merja does not read
receives it once its screen has settled. A `shell` session refuses it (`prompt_unavailable`).

| `permission_mode` | Claude Code | Codex | Gemini | Mistral Vibe |
|---|---|---|---|---|
| absent | the tool's setting | the tool's setting | the tool's setting | the tool's setting |
| `default` | `--permission-mode default` | `--ask-for-approval on-request --sandbox workspace-write` | `--approval-mode default` | `--approval-policy ask` |
| `accept_edits` | `acceptEdits` | refused | `auto_edit` | `accept-edits` |
| `auto` | `auto` | `--approve-for-me`, otherwise like `default` | `auto_edit`, the closest one | `smart-approve` |
| `plan` | `plan` | refused | `plan` | refused |
| `bypass` | `--dangerously-skip-permissions` | `--dangerously-bypass-approvals-and-sandbox` | `yolo` | `auto-approve` |

Before its version 3, Vibe receives `--agent` instead of `--approval-policy`. The mode, model and effort are kept when the session is
reopened; `Session` then shows what the tool really uses. Vibe resumes a conversation with that conversation's own model.

### Models and suggested effort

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

The request also takes `assistant`, `account_id` and `model`. `models` is empty when the tool does not give them, `effort` is
`null` when it has no such setting or nothing is known about it. A tool that does not answer within 20 seconds causes no error.
What was read from the tool is kept for 5 minutes. `text` is neither kept nor logged: the advice comes from its words, without AI
or network.

A level the user saved in the tool (`saved`) stays chosen; the advice is shown next to it without replacing it.
Send `effort` when opening only if the user touched a level or if `chosen.from` is `advice`.

`step` is `off`, `light`, `medium`, `strong`, `stronger`, `max` or `null`. `reason` is `small_change`, `draft`, `question`,
`feature`, `bug`, `edge_cases`, `refactor`, `tests`, `design`, `security`, `performance` or `large`.

### Change the effort of a running session

`GET /v1/sessions/{id}/effort` returns `levels`, `current`, `cache` (`kept`, `lost` or `unknown`: what happens to the
conversation the model already read) and `scope` (`session`, or `default` when the change also becomes the tool's default
setting). `POST` on the same route with `{ "level": "low", "as_default": false }` answers 204.

| Tool | How |
|---|---|
| Claude Code | the `/effort` slider, for this session only, read back on screen at each step |
| Codex | with the next message sent through the chat; what is typed in the terminal does not get it before that |
| Mistral Vibe | `/thinking`, only with `as_default: true` |

| Refusal | When |
|---|---|
| `effort_unavailable` | tool without this setting, agent started outside Merja, Codex without its service |
| `invalid_effort` | level not in `levels` |
| `session_busy` | the tool is working or waiting for an answer |
| `effort_needs_default` | Mistral Vibe without `as_default: true` |
| `effort_unchanged_screen` | unexpected screen or draft in the input; if a command had been sent, Escape is sent |

`session_interrupted` and `tool_closed` apply as elsewhere.

## Follow a session

- `agent` tells which tool holds the terminal: `tool`, `name`, `account_id`, `config_dir`, `conversation_id` and `chat`. `kind` never
  changes: a `shell` session where Claude Code runs stays `shell`.
- `agent.chat`: `available`; `pending`, nothing is written yet; `ambiguous`, several conversations are possible and Merja does not
  guess; `unsupported`, the tool has no readable log.
- `working`, `waiting`, `waiting_kind` (`question`, `permission`, `startup`) and `waiting_since_ms`.
- `tool_left`: send nothing, the shell would run the text.

`GET /v1/events` (WebSocket) sends `{"type":"changed","topic":"sessions","id":"…","session":{…}}`, or `"gone": true` when it no longer
exists. `resync` asks you to read everything again.

## Read and write in the terminal

```bash
merja "http://merja/v1/sessions/$ID/screen?colors=true&history=200"
merja "http://merja/v1/sessions/$ID/input" -d '{"steps": [
  {"type": "text", "text": "first line\nsecond line"},
  {"type": "key", "key": "Enter"}
]}'
```

- `position` moves forward with each output: the same number means nothing has changed.
- A text of several lines is pasted as one block, never run line by line if the program accepts pastes.
- Keys: `Enter`, `Escape`, `Tab`, `Shift-Tab`, `Up`, `Down`, `Left`, `Right`, `Home`, `End`, `PageUp`, `PageDown`, `Space`,
  `Backspace`, `Delete`, `Ctrl-` followed by a letter. An unknown key refuses the whole request before the first keystroke.
- Two inputs never mix. 200 steps and 100 KB at most.
- To write to the agent, prefer `POST …/chat/messages`: it refuses while a question is waiting.

A phone no longer shrinks the terminal for everyone: the earlier size comes back when it leaves. `PUT …/size` also sets a
minimum.

## Conversation and requests

`GET /v1/sessions/{id}/chat` works for Claude Code, Codex, Mistral Vibe and Gemini, started by Merja or not. An agent started outside
Merja does not have its hooks: its state comes from what it records about itself, its requests from its log and its screen, and replies go
through the keyboard after the screen is read again.

`terminal: true` on a request means that Merja cannot answer it: show it with a way to reach the terminal.
`POST …/chat/requests/{request}` then answers `terminal_only`.

Restore points and account changes remain reserved for sessions opened by Merja.

## Wait without polling

A session says what it is waiting for, ends its turn, and Merja writes to it. Capability `sessions.waits`.

```bash
merja http://merja/v1/sessions/$ID/waits -d '{"event": "checks", "target": "12", "minutes": 90}'
merja http://merja/v1/sessions/$ID/waits
merja -X DELETE http://merja/v1/sessions/$ID/waits/$WAIT
```

| `event` | `target` | Done when |
|---|---|---|
| `checks` | number of a PR of the folder's repository | whole workflows have ended and there is at least one check; or the PR is merged or closed |
| `port` | port | `127.0.0.1` accepts a connection |
| `session` | name or identifier of another session | it ended its turn, was closed or is interrupted |
| `command` | identifier of a `via-merja` launch | the command has ended |

`minutes`: 60 by default, 720 at most. `note`: 100 characters repeated in the notice. The answer holds `wait`, or `result` when it
was already done: nothing is recorded then. For an open PR, the answer is never immediate. 10 waits per session (`waits_full`). Without a usable `gh`, `checks` is refused right
away.

The notice goes through the queued requests, at most once, even after the agent restarts. A waiting session is counted in
`Session.waits`: it stays "working" and is not announced as finished. Waits are removed with the session. The session's `chat`
event asks to read the list again.

In the tool sessions Merja opens, two commands come first in the PATH (the tool only, not the shell left after it). Their
messages are in French:

```
merja wait checks 12 | port 3000 | session name  [--minutes N]
merja cancel ID
via-merja command args…          shortened output, exit code kept
via-merja --later command args…  Merja writes when it ends
```

`merja` never launches anything: allowing it for good opens no command. `via-merja` starts the command without a shell and exits with
its code (signal: 128 + n). Above 4,000 characters it shows the code, the duration, the error lines, the end and the path of the log, kept
7 days. Output and errors are merged on standard output. No
lasting permission is ever offered for a command that goes through `via-merja`.

Claude Code and Codex also get the `merja` MCP server (`notify_when`, `cancel_notice`). Gemini and Mistral Vibe get a short note at
the end of the first message, removed from the thread. Codex's sandbox refuses the socket: the command then drops its request in a
folder of the session under `/tmp`, and `via-merja --later` stays in the foreground.

## Carry on in a new session

Capability `sessions.recap`.

```bash
merja http://merja/v1/sessions/$ID/recap -d '{"source": null}'
merja http://merja/v1/sessions/$ID/recap
merja -X DELETE http://merja/v1/sessions/$ID/recap
```

`state` is `none`, `writing`, `ready` or `failed`. With `source` set to `agent`, Merja puts a short request in the queue
(marked `recap`; removing it cancels the recap) and reads the answer once the tool is at rest. With `merja`, it writes
the recap without AI: requests, last answer, changed files, folder, branch. `null` lets it choose. If the tool cannot
answer, or has returned nothing 3 minutes after the request was sent, Merja's own recap replaces it and `source` says so.

`continues` when creating a session names the one it carries on: the origin's recap is then dropped.

## Change of subject

Capability `sessions.topic`. Claude and Codex have the `new_topic` tool, the others the command `merja topic <<'FIN'`: a
title line, then the request, which the shell does not interpret. Merja alone decides whether to show the card: a
context of at least 100,000 tokens and twice that of the first answer (unknown context: at least 6 requests), no title already refused nor two
refusals, no team nor scheduled task, and at least 6 requests since the last `stay`. A reminder goes with each request for which the
card would be shown: through its hook for Claude Code, at the end of the message and removed from the thread for the others.

```bash
merja http://merja/v1/sessions/$ID/topic
merja http://merja/v1/sessions/$ID/topic -d '{"action": "open"}'
```

`open` starts a new session (same tool, folder, account and mode) with the request, `stay` has the request handled here,
`close` removes the card. Writing something else in the session removes it too. `Session.waiting` is left alone.

## Proof of completion

Capability `sessions.proofs`. What really ran since the last code change, read from the conversation and never from what
the tool claims. Merja runs no check itself.

```bash
merja http://merja/v1/sessions/$ID/proofs
merja -X POST http://merja/v1/sessions/$ID/proofs/run
```

The read returns `changed_at_ms` and a list `items`, one per kind (`tests`, `types`, `lint`, `build`) with `state`,
`label` (the command), `at_ms`, `passed`, `failed`, `skipped` (`null` when the output does not say) and `partial` (only a
part: one file, one filter, one package). The list is empty while the tool is working, when the session changed no code,
or for a tool without a conversation. The `changed` event with topic `chat` says to read again.

| `state` | meaning |
|---|---|
| `passed` | run after the last change, with exit code 0 for the check itself |
| `failed` | a non-zero code that is its own, or failures announced in the output |
| `stale` | the code changed since |
| `not_run` | the project declares it (`package.json`, `Cargo.toml`, `pyproject.toml`, `go.mod`), nothing ran it |
| `unconfirmed` | run, without proof: filtered output without `pipefail`, followed by `;`, `\|\| true` or `&`, background, interruption, no test executed, unknown date or folder; or a script with a telling name (`devcheck`, `./scripts/test.sh`) or a sub-agent may have run this check |
| `running` | still running |

`run` queues a request naming the checks not run, stale or unconfirmed, and returns the queue.
`nothing_to_run` (409) when there is none, `chat_unavailable` (404) for a session without a conversation.

The repository judged is the one the tool changed last, even if the session started elsewhere: a worktree counts for
itself. Checks run in another repository are ignored. When several repositories changed, a success is `partial`.

Limits: commands run by a sub-agent are not read; what a script with an unknown name does (`./check.sh`, `npm run check`)
is not guessed; outside a Git repository, or beyond 20,000 files, nothing is said to have passed.

## Starting weight

Capability `projects.weight`. What a session weighs before any work, by tool, account and project. No model is called.

```bash
merja "http://merja/v1/projects/$ID/weight?tool=claude&account_id=claude"           # last measure
merja -X POST "http://merja/v1/projects/$ID/weight?tool=claude&account_id=claude"   # measure
merja -X PUT http://merja/v1/projects/$ID/cuts -d '{"tool": "claude", "account_id": "claude", "mcp": ["figma"], "skills": []}'
```

`tool`: `claude`, `codex` or the identifier of a tool whose `weighs` is true in `/v1/assistants`. Without `account_id`, the original
account. The measure runs in the background: `state` is `measuring`, then a `projects` event invites you to read again.

| `state` | meaning |
|---|---|
| `ready` | measured |
| `measuring` | being measured |
| `missing` | never measured, no result, or a cut has changed since: `total` is then `null` |
| `needs_session` | this tool only says so after a session in this project |
| `unavailable` | this tool does not say |

`total` and every `amount` carry `tokens` and `source` (`measured` or `estimated`); `null` means unknown. `first` is the first reply of the
last session. `parts` details `system`, `tools`, `instructions`, `skills`, `mcp` and `other`, with their items: `can_cut`, `off`, `used`
(sessions that used it, out of `sessions`) and `advice` (`never_used`, `duplicate`).

`cuts` replaces the whole list for this tool in this project; an empty list restores everything. It starts a new measure and holds for
sessions opened or reopened afterwards. `cannot_cut` (422) if the tool cannot do it.

## Copies and worktrees

```bash
merja http://merja/v1/sessions -d '{"kind": "claude", "cwd": "~/projets/site", "copy": {"name": "contact", "fresh": true}}'
```

- `fresh`: a new branch, from the main branch of the remote repository, fetched just before. `base` picks another branch. A branch or
  folder that already exists is refused: `branch_exists`, `folder_exists`.
- Without `fresh` or `base`, the earlier behavior is kept: start from the last local commit, reuse a branch of the same name.
- `GET /v1/projects/{id}/worktrees` lists every Git worktree, even those created elsewhere: branch, pull request, last activity, open
  sessions. `pulls_known: false`: GitHub did not answer, a missing pull request proves nothing.
- `PUT …/worktrees/label?path=`: `{"name", "note"}`. `PUT /v1/projects/{id}/color`: `{"color"}`. `null` clears.
  The name and the note are replaced together: send back the one you are not changing. The apps show this name and follow the
  `projects` event.
- Removing a copy is refused while a program works in it, even one started outside Merja (`copy_has_processes`).

## Accounts and limits

`POST /v1/usage/limits` asks each Claude account for its limits through `claude -p /usage`, without opening a session, and answers at once.
The `usage` event announces the figures, read from `GET /v1/usage`. A reading less than five minutes old is not repeated. Between this
reading and a session's status line, the most recent wins. `model_limits` holds the limits specific to one model.

`GET /v1/accounts` lists in `detected` the accounts found in the home: sending one of them back unchanged to `POST /v1/accounts` adds it.

## Attached files

```bash
curl -s --unix-socket ~/.local/state/merja/agent.sock --data-binary @quote.pdf \
  -H 'content-type: application/octet-stream' "http://merja/v1/sessions/$ID/files?name=quote.pdf"
merja "http://merja/v1/sessions/$ID/chat/messages" -d '{"text": "Review this quote", "files": ["<id>"]}'
```

100 MB per file, ten per message, 1 GB per session. They are erased when the session is closed, after seven days at the latest.

A PDF is recognised by its content, whatever its name. The agent writes its text, page by page, to `<name>.md` next to the original, and
the message cites that file then the original, followed by “(original, only if the text is not enough)”. The answer to the upload carries `text`: `extracted`, or `missing` (scan, password,
damaged file, reading too long); the field is absent for any other file, or while the reading is not over. The upload waits 2 s for it at
most, the departure of the message 10 s at most, then leaves with the original alone. With no text, the path
is followed by “(no text to extract, open it as is)”. The `.md` is cut at 2 MB, counts in the session total and is erased with the original. No character recognition, no picture
described.

## Agent version

The agent is never replaced without consent. `merja-agent install` refuses when another version is in place
(`agent_version_differs`); `--replace` gives consent. `GET /v1/agent/versions` returns the running version and the previous one,
`POST /v1/agent/rollback` goes back to it under the same supervision as an update. Apps 0.5 and earlier keep their old installer, which
does not ask.

## Not proven yet

- Gemini with a real account: opening it and its sign-in request are verified, its conversation only on recorded logs.
- Codex: using `/resume` to reach a conversation already loaded by another session only shows at the first message.
