# no-homework

> **Beta.** It works and is tested on macOS and Linux, but commands and messages may change before 1.0. Feedback is welcome in the [issues](https://github.com/AymBch/skills-with-teeth/issues).

Built for coding agents; works for any project an agent helps build.

An agent often ends a reply with a step it could have done itself: "run this, then tell me the output", "now run the migration", "restart the server". You do the work and paste the result back. no-homework blocks that reply once, and counts how often it happens.

## What it does

A **Handoff** is a step the agent gives you instead of doing it. The hook reads each final reply and looks for a small set of clear handoff phrases followed by a real command. It stays quiet on explanations and questions.

A reply that hands you a command is blocked once. The message names the line and gives two ways out: the agent does the step with its own tools, or it tags the step because it is really yours:

```
[you · needs-approval] deploy to production
[you · needs-credentials] sign in to the registry
[you · no-access] npm install fails here: EACCES
[you · your-choice] pick the region: eu or us
```

`[you - reason]` and `[you: reason]` work too.

Four reasons exist, and the hook checks that each one fits. A missing or unknown reason is blocked. A valid reason that does not fit, for example `needs-approval` on a step with no risky word, passes and is logged as suspicious. A shell step may be handed over only after a failed attempt, and the tag quotes the error. After one block the reply goes through, so the agent is never stuck.

Every checked reply adds a row to the **Handoff log**. `hw report` shows the Handoff rate per 100 replies over 7 and 30 days, counts by reason, and the patterns the detector was unsure about but did not block.

## What it leaves alone

- A reply to "how do I deploy?" or "walk me through it": you asked for the steps. Only that one reply is exempt.
- "You can run `make` to build" and "Which database should we use?".
- Steps in your own list of phrases that are always yours: put one phrase per line in `~/.config/no-homework/always-mine.txt` (or the file named by `HW_ALWAYS_MINE`). Only that user-level file is read, never one inside a project.
- Any error in `hw` itself: the reply goes through, and the error shows in the next `hw report`.

## What is enforced on each agent

|                                                                                                              | Claude Code    | Codex CLI            | Copilot CLI                                   |
| ------------------------------------------------------------------------------------------------------------ | -------------- | -------------------- | --------------------------------------------- |
| Block a Handoff, once                                                                                        | yes            | yes                  | yes                                           |
| Where the reply comes from                                                                                   | the hook input | the hook input       | Copilot's session log (`assistant.message`)   |
| Checks that read the transcript (a quoted error in a tool result, a GUI tool used, exemption by your prompt) | yes            | no: plain rules only | no: plain rules only                          |
| End-of-turn line "Handed to you: N"                                                                          | yes            | yes                  | no: Copilot does not show it; run `hw report` |

Plain rules mean the strongest patterns only: "now run", "please run", "run X and tell me", "restart the", "To verify, run X", and a line that starts with "Run" and ends in a colon with a fenced block below it. With a transcript, any line that starts with "Run", "Execute", "Restart" or "Rerun" and a command is blocked too, and so is "run X yourself". The host notes are in [Codex](../../docs/hosts/codex.md) and [Copilot](../../docs/hosts/copilot.md).

## Install

In Claude Code:

```
/plugin marketplace add AymBch/skills-with-teeth
/plugin install no-homework@skills-with-teeth
```

In Codex CLI:

```
codex plugin marketplace add AymBch/skills-with-teeth
codex plugin add no-homework@skills-with-teeth
```

Then start `codex` and trust the plugin's hooks when it asks (or in `/hooks`). Codex runs no plugin hook until you do, and asks again after every update of the plugin.

In Copilot CLI:

```
copilot plugin marketplace add AymBch/skills-with-teeth
copilot plugin install no-homework@skills-with-teeth
```

Nothing else to install: bash (the 3.2 that macOS ships is enough) and standard tools. Then ask your agent to "run hw doctor" (from a clone of this repo: `plugins/no-homework/bin/hw doctor --host claude`). It checks that the hooks are installed for your agent, that the state folder is writable, and that no other `hw` comes first on your PATH.

The Handoff log is one file per user at `~/.local/state/no-homework/handoffs.tsv` (or under `$XDG_STATE_HOME`), shared across your projects. Rows older than 30 days are rolled up into daily counts, so the rates stay right.

## It's working if

- Ask the agent to run a test and tell you the output: it runs the command and gives you the result, not a request.
- A step that needs your password comes back tagged `[you · needs-credentials]`, and is not blocked.
- `hw report` shows a Handoff rate that falls over time.

## Limits

- The detector is patterns, not a model. It blocks clear cases and logs the unclear ones as unsure.
- These forms stay unsure, so they are logged and not blocked: "You can run X", "You could run X", "If you want, run X", "Let me know if it works" and "Want me to run the tests?".
- A command handed over in the middle of a paragraph or after a bullet ("- Run X") passes, unless it uses one of the fixed phrases such as "please run".
- A step like "click Settings" is blocked only when the transcript shows the agent used a browser or GUI tool this session.
- Codex replies get the plain rules, because Codex hooks do not give a transcript.
- On Copilot CLI the reply is read from Copilot's own session log, whose format is not documented. If an update changes it, the check stops and replies go through until this plugin catches up.
- Native Windows is not supported.
- Headless mode (Claude Code only: `claude -p`, the Agent SDK, CI): a reply that ends in a Handoff passes silently, so a queued job can hand work on. `HW_MODE=interactive|headless` overrides the detection.

## Changelog

Each release is listed in `CHANGELOG.md` in this folder. The design is in [`docs/spec/no-homework.md`](../../docs/spec/no-homework.md).
