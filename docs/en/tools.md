# What Merja does with each tool

[Français](../fr/outils.md) · [Documentation](README.md)

A feature is first sought in Merja, around the tool, so it works with all of them. A tool that cannot do something does not show the
option.

- **Native**: the tool allows it, Merja uses it.
- **By command**: the agent goes through a short Merja command, in its terminal.
- **Unavailable**: the option is not shown.

| Feature | Claude Code | Codex | Gemini CLI | Mistral Vibe | Others, in a terminal |
|---|---|---|---|---|---|
| Choose the model when opening | native | native | native | native | unavailable |
| Choose the reasoning when opening | native | native | unavailable | native | unavailable |
| Level advised from the request | yes | yes | unavailable | yes | unavailable |
| Change the reasoning during a session | native, for the session | native, from the next message | unavailable | native, also changes your setting | unavailable |
| Keep the reasoning when reopening | yes | yes | unavailable | no, Vibe goes back to your setting | unavailable |
| Wait without a loop (pull request checks, port, another session) | native | native | by command, to be proven | by command | unavailable |
| Be told when a long command ends | native, without Merja | by command, to be proven | by command, to be proven | by command | unavailable |
| Short output for tests and builds | native, without Merja | by command | by command, to be proven | by command | unavailable |
| Write a recap for another session | yes | yes | yes, to be proven | yes | unavailable |
| Start from a recap | yes | yes | yes, to be proven | yes | unavailable |
| Report a change of subject | native | native | by command, to be proven | by command | unavailable |
| Read the text of an attached PDF | yes | yes | yes, to be proven | yes | unavailable |
| See what was checked after a change | yes | yes | yes, to be proven | yes | unavailable |
| See what a session weighs at the start | measured | estimated | unavailable | estimated, after one session | unavailable |
| Turn a skill off for a project | native | native | unavailable | native | unavailable |
| Turn an MCP server off for a project | native | native, if it is in your settings | unavailable | unavailable, it only weighs its name there | unavailable |
| Read a smaller screenshot | native, with Opus and Sonnet | by MCP tool, phone screenshots | unavailable | unavailable | unavailable |
| Not read an unchanged screen again | native | by MCP tool | unavailable | unavailable | unavailable |

## Waiting without a loop

An agent that waits reads its whole conversation again at every check. With Merja, it says what it waits for and ends its turn; Merja
watches from your server, then writes to it, in the app's language: "Pick up where you left off." in English.

- **What can be waited for**: the end of a pull request's checks, a port that answers, another session that ends its turn, the end of a
  long command. One hour by default, twelve at most.
- **You see the wait** above the message field, with its time limit, and **Stop waiting** ends it. The session shows
  "Will resume by itself". A wait survives a restart of the agent.
- Claude Code and Codex have an MCP tool for this, `notify_when`. Gemini CLI and Mistral Vibe have the `merja` command, which a short note
  tells them about in the first message; it does not appear in the thread.
- A pull request's checks need `gh`, signed in to GitHub. Merja waits for whole workflows to end, not only for the steps already shown.

**`via-merja command`** runs tests or a build, keeps the full log in a file, and only returns the exit code, the errors, the end and the
path of the log. The original exit code is kept. The command goes through the tool's terminal, so through its permissions. Merja never
offers to allow it for good: that would open every command. In the terminal, that option comes from the tool: do not take it for
`via-merja`. `merja` itself launches nothing.

Gemini CLI and Mistral Vibe only hear about `via-merja` in a session that runs its commands without asking. Claude Code already shortens
its output: Merja does not mention it there.

Tried with the real Claude Code, Codex and Mistral Vibe: each waits for a port without a loop and carries on by itself. On noisy tests,
three runs per case, Vibe's conversation drops from 21,000 to 7,000 tokens on average. To be proven: Gemini CLI.

## Carrying on elsewhere

**Recap.** The agent writes a recap, you read it over, and a new session carries on, with the same tool or another. Tried with the real
tools on a small module to finish, judged by hidden tests: started by Claude Code, it was completed by Codex, by Mistral Vibe and by another
Claude Code session, with nothing explained again. Claude Code, Codex and Vibe write their recap in under 30 seconds.

**Change of subject.** The tool reports an unrelated request, through the MCP tool `new_topic` or the command `merja topic`. Merja only shows
the card in a conversation of at least 100,000 tokens. Measured with Codex, on the same request: 121,000 tokens read in a new session, against
417,000 in the former one. Most are read from the cache, much cheaper: the difference in cost is smaller, and nil in a conversation half as
long. To be proven: Gemini CLI.

## Attached PDFs

The server reads the PDF before the AI does: it receives the text, page by page, then the original for a doubtful table or a diagram.
Nothing to install, and the extraction sends nothing to another service. Exponents that a table loses in reading are put back, or the
table is flagged. A scan, a protected or damaged PDF goes alone, and the AI is told: there is no character recognition.

Measured on a 15-page paper and four questions, with right answers every time: the AI answers in 6 to 8 seconds instead of 20 to 23, and
Claude Code and Codex read three to five times less context again. Vibe only gains time. On a two-page document, the gain is small.

## Screenshots

An agent that checks a page reads many screenshots, often larger than it needs. Merja shrinks them as the AI reads them. The file is not
changed.

- **Size**: a computer screen goes down to 60% of its width, a phone screenshot to 468 pixels. A whole page, very tall, a small image and the
  images you attach stay as they are.
- **Full size**: the AI gets it by reading the same file again, if some text cannot be read.
- **Unchanged screen**: when a screenshot is identical, pixel for pixel, to another one already read in the conversation, the AI is told so in
  one sentence instead of receiving the image. After the conversation is summarized, Merja forgets what it has seen.
- **Depending on the model**: Opus and Sonnet for Claude Code. Haiku misses defects on a smaller image, so it keeps the full size, like any
  model that has not been measured. Codex, with astra and luna, only shrinks phone screenshots, to 780 pixels: on a computer screen the gain
  was thin and it asked for the full size again.

The conversation says so in the detail of the reading. *Settings → AI tools → Shrink screenshots* (*Shrink screenshots* on the iPhone) turns it all off.

Measured on two test screens with eight defects each. Claude Code with Opus and Sonnet: half the tokens for a computer screen, a quarter for
a phone, with 7 and 8 defects found as in full size. One exception: a typo that Sonnet saw one time out of three in full size, and never on
the smaller image. Codex: about 1,900 fewer tokens per phone screenshot, as many defects. Mistral Vibe hardly finds any on a smaller screen,
and an unchanged screen is too rare to cover the weight of the feature: it does not have it. Gemini CLI is not concerned: according to its
documentation, an image weighs the same number of tokens there whatever its size.

## The starting weight

Instructions, skills and MCP servers are read again with every message, even when they are not used. Merja starts the tool without writing
to it, reads what it loads, and calls no model.

- **Measured**: the number comes from the tool, or from the first reply of a real session. **Estimated**: worked out from the length of
  the text, or after a cut that no session has confirmed yet. **Unknown**: the tool does not say.
- Started without a terminal, a tool does not load all that it loads inside one. The total is therefore set on the first reply of your last
  five sessions in the project, and the difference shows under "Not itemized".
- A cut holds for one project and goes through the launch options: your settings files are not changed. So it only holds for sessions opened
  with Merja. Merja's own tools and the skills of a Claude Code plugin cannot be turned off here.
- Merja points out what has not been used in the project's sessions for 30 days, from five sessions and 300 tokens up. It never turns
  anything off by itself.

Tried on real sessions, compared with their first reply: for Claude Code, two MCP servers and three skills turned off lower the start by
12%, within 1% of what Merja announced; for Codex, ten skills turned off, 3% less; for Vibe, one long skill turned off, 5% less. To be
proven: an MCP server turned off in a Codex conversation. Gemini CLI does not give this detail.

## The AI's reasoning

The tools say "effort", "reasoning" or "thinking": the time the model spends thinking. More reasoning helps with a hard problem, and
costs time and tokens for nothing on a small change.

Merja reads the models, their levels and your saved setting from the tool, without calling a model. The advice comes from the words of
your request, with simple rules and no AI.

| Level | Advised for |
|---|---|
| Low (Light on the iPhone) | a small change, a draft, a short question |
| Medium | a well-defined feature |
| High | a bug, edge cases, code to reorganise, tests |
| Very high | an architecture, security, slowness, several parts at once |
| Max | never advised |

- **Your setting comes first.** A level saved in the tool stays selected; the advice is shown beside it. The advice is only preselected
  when nothing is saved.
- When in doubt, no advice: the model keeps its usual level.
- **Changing during a session** does not touch your settings with Claude Code and Codex. Vibe always saves the new level for later: the
  app asks for your consent.
- On older Claude models, changing makes the whole conversation be read again, and so counted again: the app says so first. Codex and
  Vibe do not document this point.
- Vibe refuses a model or a level when resuming a conversation: it applies your saved setting.

Reading models and levels was tried with the real Claude Code, Codex, Gemini CLI and Mistral Vibe. Changing during a session was tried
with the real Claude Code and Vibe, and with Codex's service. To be proven: that change from the app in a real Codex session.
