# The agent

[Français](../fr/agent.md) · [Index](README.md) · [Architecture](../../ARCHITECTURE.md) (French) · [Limits without root](../../ROOT-LIMITS.md#limits-without-root)

A single static Linux binary, tmux included. It runs as the user, without root, and only writes inside
their home.

## Build

Tooling lives in `.toolchain/`, loaded with `. scripts/env.sh`.

```bash
scripts/build-tmux.sh      # dist/tmux/{x86_64,aarch64}, only once
scripts/build-agent.sh     # dist/agent/{x86_64,aarch64}
```

## Commands

| Command | Effect |
|---|---|
| `merja-agent install --plan` | prints what would be done, and does nothing |
| `merja-agent install --device "My Mac"` | installs, starts and prints a token as JSON |
| `merja-agent status` | state of the running agent |
| `merja-agent pair` | shows a single-use QR code and link to [connect an iPhone](iphone.md) |
| `merja-agent uninstall` | removes everything, refuses if terminals are open (`--force` closes them); `--keep-keys` leaves Merja's SSH keys in place |
| `merja-agent openapi` | description of the API |

The token is printed once: only its hash is stored. Running `install` again is safe, terminals stay open
and one more device is authorized. If another version is in place, `install` refuses and touches nothing:
`--replace` gives consent.

## Files

| Path | Content |
|---|---|
| `~/.local/bin/merja-agent` | link to the active version |
| `~/.local/share/merja/` | installed versions, embedded tmux |
| `~/.local/state/merja/` | sessions, lined up requests (`queue.json`), scheduled tasks (`routines.json`), saved requests (`prompts.json`), handed over issues (`issues.json`), attached files (`files/`), versions (`versions.json`), restore states (`points/`), usage readings, sockets |
| `~/.config/merja/` | `config.json`, names, notes and colors of projects and worktrees (`projects.json`), certificate, token hashes, dictation service and its key (`voice.json`) |
| `~/.config/systemd/user/merja-{agent,tmux}.service` | the two services |

Settings in `config.json`, all optional: `port` (7410), `tailscale` (`true`), `roots` (project folders,
also chosen in the app), `accounts`, `auto_update` (`false`), `trust_folders` (`false`, approve
folders without asking). Restart the agent after editing it by hand.

### A server installed under Merja's former name

Up to 0.5.0, the project had another name. The agent reads it from the existing installation and takes that over at startup.

The update renames the folders in `~/.config`, `~/.local/state` and `~/.local/share`, then leaves a link at each former
location, including in `~/.local/bin`: open terminals, authorized devices and a return to 0.5.0 keep working.

Both services keep their former name, because changing the tmux one would close every terminal.
`systemctl --user list-units '*-agent.service' '*-tmux.service'` shows them. The server protection keeps its SSH and fail2ban
files too. `merja-agent uninstall` removes the folders, the links and these services. A new installation then only creates the
new ones.

## Other AI tools

They are installed in the home, without root. Those distributed through npm use their own Node.js, in `~/.local/share/merja-tools`, with a launcher in `~/.local/bin`. `merja-agent uninstall` leaves this folder in place. How updates work is described in [the app](app.md#update-the-tools).

## API

Contract: [`api/openapi.json`](../../api/openapi.json). The terminal stream is described in
`crates/merja-protocol/src/stream.rs`. On the VPS, the local socket needs no token:

```bash
curl --unix-socket ~/.local/state/merja/agent.sock http://merja/v1/health
```

Everything another program can do this way, capability by capability: [drive the agent](driving.md).

## Apps in development

`GET /v1/ports` lists the ports opened by the agent's user from a project or one of its worktrees. The agent reads them from `/proc`, then asks once for the home page (`GET /`) to tell whether the port speaks HTTP and shows a page. The Mac app then opens that port over SSH.

`GET /v1/ports/{port}/stream` opens a TCP connection to one of these apps, carried by a WebSocket: the iPhone uses it to
show the page. Each binary message is a piece of the stream. A port that `/v1/ports` does not list answers
`app_not_found`: neither a database nor a service of the server goes through here.

## Server protection

`GET /v1/security` describes what protects the server, without administrator rights: a `null` value means that the agent
cannot know. `POST /v1/security` opens a terminal where `sudo` runs the script
[`apply.sh`](../../crates/merja-agent/src/security/apply.sh), the same one returned in the `script` field, where each `⟦français¦english⟧` passage keeps only your language. The agent
itself never becomes an administrator. `scripts/test-security.sh` applies this script to real, disposable Debian and
Ubuntu systems.

## Change a session's account

`POST /v1/sessions/{id}/account` closes the tool, copies the conversation into the chosen account's folder, then reopens the session. If it fails, the session is reopened on its previous account. Sign-in files are neither read nor copied. `~/.local/state/merja/moves.json` records each move, so tokens are counted on the right account.

## Scheduled tasks and saved requests

`/v1/routines` creates, changes and removes tasks; `POST /v1/routines/{id}/run` runs one right away. The agent reads the
clock every second, without cron, and records a run before starting it: it leaves at most once. If the agent stops while
starting it, the run is recorded as failed instead of being started again. The request goes through the lined up requests.
`/v1/prompts` keeps the saved requests. Limits: 50 tasks, 20 runs kept per task, 200 requests, names of 80 characters.

## Past conversations

`GET /v1/search?q=` searches the Claude Code and Codex logs of all accounts. `POST /v1/conversations/open` returns the
session open on a conversation, or resumes it. `GET /v1/digest?day=&timezone=` gathers one day. No index is kept: the logs
are read each time, and nothing is sent to an AI. A search stops after 3 seconds or 30 results (100 at most on request) and
says so with `partial`. A new search from the same device stops the previous one. The agent accepts two characters or more;
the app asks for three.

## Restore states

Before a request, the agent writes the project files into the repository's objects and holds them with
`refs/merja/points/<session>/<state>`. The request text (200 characters at most) and the list of paths not to touch stay in
`points/`. Routes: `GET /v1/sessions/{id}/points`, `…/points/{state}`, `POST …/restore`. The limits are in [the
app](app.md#rewind). States that are too old or have no session are removed every hour. `merja-agent uninstall` leaves the
references in your repositories.

## GitHub issues

`GET /v1/issues`, `GET /v1/projects/{id}/issues/{number}` and `POST …/start` go through `gh`, whose token is not read. The
issue text is handed over between two lines marked with a random value, and `@path` mentions are disarmed. See [the
limits](app.md#issues).

## Skill library

The `/v1/library` API installs skills from public GitHub repositories, after a preview. Git must be
installed. Skills go to the `skills/` folder of each Claude account and to `~/.agents/skills` for Codex.
Repository copies live in `~/.local/state/merja/library/`. A development build reads
`MERJA_SKILLS_BASE` to replace `https://github.com` (demo, tests).

## Troubleshooting

| Symptom | What to do |
|---|---|
| The agent does not answer | `systemctl --user status merja-agent`, then `journalctl --user -u merja-agent -n 50` |
| Log without systemd | `~/.local/state/merja/agent.log` |
| No Tailscale address in `listening` | `tailscale ip` must answer; the agent checks every 15 s |
| More details | `systemctl --user edit merja-agent`, then `Environment=MERJA_LOG=debug` |
| Terminals lost at logout | see lingering in [ROOT-LIMITS.md](../../ROOT-LIMITS.md#limits-without-root) |
