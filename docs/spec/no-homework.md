---
id: no-homework
status: settled
---

# no-homework

## Problem

An AI coding agent often ends a reply by handing the user a step it could have done itself: "run this, then tell me the output", "now run the migration", "restart the server". The user does the work, pastes the result back, and the job takes longer than it should. Some handoffs are right: a password the agent must not see, a deploy the user must approve, a button only a person can click. The trouble is that nothing tells the two apart, so the user cannot see how often the agent passes work back. Prompt text such as "do it yourself when you can" is forgotten at the next turn, and nothing checks it.

## Solution

Install the no-homework plugin. Its hooks read each final reply. A **Handoff** is a step the agent gives the user instead of doing it. The detector is narrow: it blocks a small set of high-precision handoff phrases followed by a concrete command. A Handoff the agent gives on purpose carries a tag, `[you · <reason>] step`, that names one of four reasons, and the hook checks that the reason fits the step and the transcript. A reply that breaks the rule is blocked once, with a message that names the line and gives both fixes: do the step with its own tools, or tag it. After that one block the reply goes through. Every checked reply adds a row to the **Handoff log**, so `hw report` shows how often replies hand work back, per 100 replies, over 7 and 30 days. Unsure cases are logged and never blocked, so the detector stays quiet on explanations and questions.

## User stories

1. As a developer, I want the agent to run a shell command itself before it asks me to, so that I am not the runner for work the agent could do.
2. As a developer, I want a step the agent really cannot do (a password, an approval, a click only I can make) to pass with a reason, so that the hook never blocks a correct handoff.
3. As a developer, I want the block message to name the line and both fixes, so that the agent can correct the reply in one turn.
4. As a developer, I want an answer to "how do I deploy?" to show the steps, so that the hook does not block the answer I asked for.
5. As a developer, I want a standing list of steps that are always mine, so that the hook respects my own rules without asking every time.
6. As a developer, I want `hw report` to show the Handoff rate per 100 replies with counts by reason, so that I can see whether the agent is getting better.
7. As a developer, I want the end-of-turn line on a turn with a handoff or block only, so that clean turns stay quiet.
8. As a developer on any supported host, I want the same rules everywhere, so that switching agents does not change what counts as a Handoff.
9. As a developer with two `hw` commands installed, I want `hw doctor` to warn me which one runs first on my PATH, so that I know which tool I am using.

## Implementation decisions

- **Plugin**: `plugins/no-homework/`, listed in the root marketplace file (ADR 0005), with one manifest per host (ADR 0016). It is below `1.0.0`, so its `plugin.json` and `marketplace.json` descriptions start with `Beta: `. The README line: "built for coding agents; works for any project an agent helps build".
- **`hw` CLI** (ADR 0008): all logic lives here. Hooks only translate host JSON into `hw` calls and back. Subcommands:
  - `check`: reads a final reply on stdin, with optional `--host`, `--session`, `--transcript <path>` and `--continuing` (the host says the agent is already continuing from a block, so a reply that would be blocked is logged and passes). Exits non-zero with the block message when the reply breaks the rule. Writes one Handoff log row per reply. Runs the daily roll-up first when the last one is more than a day old.
  - `report`: the 7- and 30-day Handoff rate, counts by status and reason, the suspicious count, and the top unsure patterns.
  - `doctor [--host claude|codex|copilot]`: checks that the hooks are installed for the host, that the host's own installed config names the plugin where that can be read from local files (Claude Code: the plugin enabled in the user's settings; Codex and Copilot CLI: the plugin's directory in the host's plugin store; a config it cannot find is reported as "not found, cannot verify" and is not an error), that the state directory is writable, and that no other `hw` is first on PATH. When one is, it names both paths.
  - `fail <message>`: records an error in `errors.tsv` for the next `report`. Hooks use it when `check` exits with anything but pass or block (fail open, ADR 0007).
  - No `tick` or `log` subcommand in v1. Nothing is timed, and `check` alone writes the Handoff log.
- **Detector** (ADR 0017). Each pattern writes its label into the Handoff log:
  - `shell-handoff`: a handoff phrase (now run, please run, run this, restart the, paste this, you'll need to run, you need to run) followed by a fenced or inline shell command on the same or the next line.
    Also a line that starts with `run`, `execute`, `restart` or `rerun` and a command, after an optional list number, opener (now, then, next, first, finally, also) or lead-in (to verify, to check, to test, to confirm, to fix it); and `run` a command `yourself` anywhere in the line (ADR 0022). Blank lines may stand between a line with one of these verbs that ends in a colon and its fence.
  - `next-steps`: a numbered list where items of that kind hand a command to the user.
  - `run-and-tell`: "run X and tell me", "paste the output", "let me know what it says", with a concrete command.
  - `verify-handoff`: "let me know if it works", "test it and tell me", with no concrete command. Logged, not blocked in v1.
  - `permission-ask`: "Want me to run the tests?". Logged as unsure, not blocked in v1.
  - `gui-step`: "go to Settings", "click", "open the menu". Logged as unsure unless the transcript shows a browser or GUI tool used this session (ADR 0018).
  - `you-can-run`: an offer with a concrete command: "you can run", "you could run", "if you want, run". Logged as unsure, never blocked (ADR 0022).
  - With no transcript, only the strongest patterns apply: now run, please run, run X and tell me, restart the, a line that starts with "Run" and ends in a colon with a fence below it, and "to verify, run X".
  - Never a Handoff: a sentence ending in "?" that starts with Which, What, Should, Do you or Would you prefer; and "to do this, run". These are never blocked.
- **Tag grammar**: a line that starts, after optional indentation or a list marker, with `[you · <reason>]` (a middle dot with a space on each side), then the step text. `[you - <reason>]` and `[you: <reason>]` count as the same tag, because agents drop the middle dot. A tagged line is exempt from detection once its reason passes its check. A tag whose reason is not one of the four counts as no reason (ADR 0019).
- **Reasons and checks** (ADR 0019). Exactly four reasons. A missing reason, or a reason that fails its check as no reason, is blocked. A reason that is valid but whose check fails passes through, logged as suspicious.

  | reason            | check                                                                                                                       | check fails                                                                      |
  | ----------------- | --------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------- |
  | needs-approval    | contains a risky word: deploy, push, publish, delete, drop, migrate, send, pay, merge to main, force, production            | suspicious, passes                                                               |
  | needs-credentials | mentions password, token, API key, login, sign-in, 2FA or OTP                                                               | suspicious, passes                                                               |
  | no-access         | quotes an error; the quoted error appears in a tool result in the transcript (with no transcript, a quoted error is enough) | no quoted error: no reason, blocked; quote not in transcript: suspicious, passes |
  | your-choice       | is not a command and does not contain a fenced block                                                                        | suspicious, passes                                                               |

- **Try first** (ADR 0018): a shell step may be handed over only after a failed attempt, and the tag quotes that error, for example `[you · no-access] npm install fails here: EACCES`. A shell step with no attempt is not a Handoff and is blocked.
- **Capability**: assume shell and file tools on every host; no per-host capability config. GUI steps are never blocked as a guess. They are blockable only when the transcript shows a browser or GUI tool used this session.
- **Exemption by user prompt**: a reply to a user prompt that asks for instructions (how do I, how can I, what's the command, steps to, walk me through, show me how, give me the command) or says the user will do it (I'll run it, let me run, don't run) is exempt. The exemption covers only the reply to that prompt. An exempt reply still gets a Handoff log row, with status `exempt` and the triggering phrase. Without a transcript there is no user prompt to read, so no exemption applies.
- **Allowlist** (ADR 0019, following ADR 0009): `~/.config/no-homework/always-mine.txt`, or the file named by the env var `HW_ALWAYS_MINE`. One phrase per line, matched case-insensitively against the step text. A matched step is exempt and logged as `exempt`. The file is read at user level only: a file in the project, or a marker in the reply, is ignored. The block message never mentions the file. If the transcript shows a tool call writing to the allowlist path in this turn, the allowlist is ignored for that turn and the event is logged as suspicious.
- **Block once, fail open** (ADR 0007): a reply is blocked at most once. If the host says the agent is already continuing from a block, the reply passes. Any `hw` error lets the reply through, and the error is shown in the next `hw report`.
- **End-of-turn line**: only on a turn with a handoff or a block: "Handed to you: N (reasons). Blocked: N." The counts come from a small per-session tally in `turns/` under the state directory, emptied when the turn ends. It goes through the host's system message. Copilot CLI does not show it, so there it appears only in `hw report`. No "done by agent" count in v1.
- **Hosts** (ADR 0016): Claude Code (`hooks/hooks.json`), Codex CLI (`hooks/codex.json`) and Copilot CLI (`hooks/copilot.json`) run the same adapters. The Claude Code Stop input carries the reply and a transcript path. The Copilot CLI Stop input has no reply text, so its adapter reads the transcript's last `assistant.message` when its phase is `final_answer`; the adapter waits up to 3 seconds for that line to be written, because the transcript is written just after Stop starts; any other shape lets the reply through. Codex transcript availability is an assumption to verify (see Open questions). Until it is verified, a Codex reply with no transcript gets the plain rules.
- **Handoff log** (ADR 0020): `$XDG_STATE_HOME/no-homework/handoffs.tsv` (default `~/.local/state/no-homework/`). Fields: date, project, status, reason, pattern label, trigger phrase (80 characters at most; never the whole reply). Status is one of blocked, tagged, unsure, suspicious, exempt, clean. Every checked reply gets one row, clean ones included.
- **Rates**: the Handoff rate is blocked and tagged rows per 100 checked rows. Unsure, suspicious and exempt rows are counted in their own columns and not in the rate.
- **Daily roll-up**: raw rows are kept for 30 days. Older rows roll into `daily.tsv` (fields: date, project, counts by status and reason), so the 7- and 30-day rates stay correct after the raw rows are gone.
- **Portability**: Bash 3.2 and standard tools only (`awk`, `sed`, `grep`), with no `jq`, Python or Node at runtime (AGENTS.md). Handle BSD and GNU differences inside the CLI. `shellcheck` passes on every script. Platforms: macOS and Linux, WSL counted as Linux.
- **Overlap**: a separate plugin with separate state. It shares no code and no ledger with no-zombies or honest-estimates.

## Testing decisions

- **Seam**: the `hw` CLI, plus each hook adapter tested as JSON in and JSON out. Tests point `XDG_STATE_HOME` at a temp dir and never touch the user's real Handoff log. `HW_NOW` is a fake clock that makes the window and roll-up tests exact.
- **Cases** (bats-core, CI on macOS and Linux). Each detector pattern and each reason check has a case that failed before its change, as AGENTS.md requires:
  - `check` passes a clean reply and writes one `clean` row.
  - `check` blocks "now run `npm test` and tell me the output" and names the line and both fixes.
  - `check` passes `[you · no-access] npm install fails here: EACCES` with status `tagged`.
  - `check` blocks a `no-access` tag with no quoted error, because that counts as no reason.
  - `check` logs `suspicious` and passes a `no-access` quote that is not in a transcript tool result.
  - `check` logs `suspicious` and passes a `your-choice` tag that holds a fenced command.
  - `check` logs `suspicious` and passes `needs-approval` without a risky word; with "deploy", it is tagged.
  - `check` logs `suspicious` and passes `needs-credentials` without a credential word.
  - `check` blocks an invalid reason such as `[you · because]`, because an invalid reason counts as no reason.
  - "Which database should we use?" is not a Handoff and is `clean`.
  - "you can run `make` to build" is never blocked; it logs `you-can-run` as `unsure`.
  - "Run the tests:" with a fenced command, "To verify, run `pytest -q`" and "Then execute `./deploy.sh` yourself" are blocked. "The hook will run", "I ran", "Run `npm test` passed" and "Run time of" are `clean`.
  - "let me know if it works" logs `verify-handoff` as `unsure` and passes.
  - "Want me to run the tests?" logs `permission-ask` as `unsure` and passes.
  - A GUI step passes as `unsure` with no GUI tool in the transcript, and is blocked when the transcript shows one.
  - "how do I deploy?" followed by a reply with "now run" is `exempt`, with the trigger phrase logged. The next turn, with a neutral prompt, blocks the same reply.
  - With no transcript, "you'll need to run" is not blocked, while "now run" is.
  - A line in the allowlist file passes as `exempt`. A project-level copy of the file is ignored.
  - An allowlist file written by a tool call in this turn is ignored and the event is logged as `suspicious`.
  - The Stop adapter blocks once and passes on the second try, when the host says the agent is continuing from a block.
  - Non-JSON hook input passes on every host.
  - A broken `handoffs.tsv` fails open, and the error appears in `hw report`.
  - The end-of-turn line is silent on a clean turn and printed on a turn with a block.
  - The daily roll-up moves rows older than 30 days (set with `HW_NOW`) into `daily.tsv`, and the 30-day rate does not change.
  - `report` shows the 7- and 30-day rates per 100 replies, with counts and the top unsure patterns.
  - `doctor` warns when another `hw` is first on PATH. The test puts a fake `hw` in a temp dir and removes it in teardown, even when the test fails.
  - The Copilot CLI adapter checks the transcript's last `assistant.message` when its phase is `final_answer`, and lets through any other shape.
- **Prior art**: `plugins/no-zombies/tests/` for the hook JSON tests and the bats layout.

## Out of scope

- Promoting `permission-ask` to blocking. The Handoff log decides this: if the pattern is common, it is the first candidate.
- A prove-it-works hook on `verify-handoff`, the future hook point.
- A real "done by agent" count (a v2 question).
- An honest-estimates check for Human tasks that are really shell work. That is a possible future change inside honest-estimates, not linked from here.
- Detection by a model. The detector is patterns only.
- Native Windows, and sharing the Handoff log across machines.

## Open questions

- **Codex transcript availability**: verify before the build whether Codex hooks give a transcript path and the user's last prompt. The assumption is that they do not, so Codex replies get the plain rules, with no exemption by prompt and no tool-result checks.
