# Copilot CLI: what the hook probe found

Recorded on 2026-12-06 with GitHub Copilot CLI 1.0.121 on macOS, using the probe in [`tests/hosts/`](../../tests/hosts/README.md). Every answer comes from a probe log line or what Copilot printed on screen. Its fixtures are in `tests/hosts/fixtures/copilot/`. Re-run the probe after a Copilot upgrade; a later version may differ.

## Answers

| # | Question | Answer on Copilot CLI 1.0.121 | Evidence |
|---|---|---|---|
| 1 | Which events fire, with what JSON? | All five. Copilot reads `.github/plugin/plugin.json` before the Claude manifest, so its own hooks file (PascalCase event names) runs. SessionStart fires at the first prompt, with `source: "new"` and `initial_prompt`. Input uses snake_case like Claude Code, plus `timestamp`. There is no `transcript_path` except on Stop, and no `permission_mode`. | Log lines say `host=copilot`; fixtures. |
| 2 | Plugin root set? Exec bit kept? | `PLUGIN_ROOT`, `CLAUDE_PLUGIN_ROOT` and `COPILOT_PLUGIN_ROOT` all point at the installed copy, plus `CLAUDE_PLUGIN_DATA` and `COPILOT_PLUGIN_DATA`. A local install copies to `~/.copilot/installed-plugins/_direct/<name>-<hash>/` and keeps `-rwxr-xr-x`. The hook's working dir is the plugin root, not the project; the project is only in the input's `cwd`. | `env`, `self` and `cwd=` in every record. |
| 3 | Which process is the agent? | The `copilot` process that runs the session: each hook's parent. It ends when the session ends. | `ptree`: `bash probe.sh` → `copilot` → the user's shell. |
| 4 | Does a deny block? | Both shapes block: Claude's `hookSpecificOutput.permissionDecision: "deny"` and a top-level `permissionDecision: "deny"`. Copilot shows "Not executed: denied by the preToolUse hook (<reason>)", with no approval prompt. | `deny-claude`, `deny-flat`: no line in `effects.log`. |
| 5 | Does a rewrite run? Is the prompt still shown? | Yes, with no decision, in both shapes: Claude's `updatedInput` and Copilot's `modifiedArgs`. The approval prompt is still shown, with the rewritten command in it. With `allow`, the rewrite runs and the approval prompt is skipped; `allow` alone also skips it. The agent is told its call was substituted. | `effects.log`: `rewritten-rewrite-claude`, `rewritten-rewrite-flat` after a prompt; `rewritten-rewrite-claude-allow` and `original allow-only` with none. |
| 6 | Shell command field? | `tool_name` is `Bash`; the command is `tool_input.command`, followed by `tool_input.description`. | PreToolUse fixture. |
| 7 | Does UserPromptSubmit text reach the model? | No. The agent read the mode file instead of answering `mango`. | `prompt-context`: answered `prompt-context`. |
| 8 | Stop block, loop guard, reply text? | A block continues the turn once, with the reason sent as a new prompt; the next Stop has `stop_hook_active: true`. There is no reply text in the input. The reply is in the transcript at `transcript_path` (`events.jsonl`): the last `assistant.message` line with `"phase":"final_answer"` holds it in `content`. It is written just after the Stop hook starts, within 0.5 s (superseded 2026-12-06: first recorded as written before). Until then the last final answer in the file is the previous turn's. | `stop-block`: `pineapple`. `fixtures/copilot/transcript-tail.jsonl`. Line counts logged every 0.5 s from inside a Stop hook (honest-estimates check, below). |
| 9 | Stop `systemMessage`? Plain text? | `systemMessage` is not shown. Plain text is ignored with no warning. | Screen. |
| 10 | SessionEnd limits; after a kill? | `/exit` fires SessionEnd at once with `reason: "user_exit"`, but Copilot exits about 2 s later and the hook is stopped with it. After `kill -9`: no SessionEnd. | `slow-end start` with no `done`. Killed session: no SessionEnd record. |
| 11 | Trust? | No hook review. The folder-trust question at first start ("Do you trust the files in this folder?") covers everything, and plugin hooks run once installed. | Screen. |

Also seen:
- Copilot runs in "Manual Approval" mode by default and asks before every shell command.
- Installing from a local path or a repo works, but Copilot warns: "Direct plugin installs (repos, URLs, local paths) are deprecated. Only plugin@marketplace installs will be supported in a future release."
- `copilot plugin marketplace add AymBch/skills-with-teeth`, then `browse`, lists both plugins from this repo's `.claude-plugin/marketplace.json` as it is.

## What this means for the adapters

- **no-zombies can rewrite on Copilot.** A rewrite with no decision keeps the approval prompt. The adapter must never send `allow`, which skips it.
- **The session owner is the hook's parent**, as on Claude Code, so the Sweep works unchanged.
- **The end-of-turn report line is invisible on Copilot**, because `systemMessage` isn't shown. A report must reach the user another way, or the README must say it is missing on Copilot.
- **Session-end cleanup gets about 2 seconds.** `nz clean` and `est tick end` must finish in that time or hand the work to a detached process; the Sweep covers the rest.
- **honest-estimates checks the reply by reading the transcript.** It waits up to 3 s for this turn's final answer after the last `user.message`. The `events.jsonl` format is Copilot's own and not documented, so a change there turns the check off; the adapter must fail open.
- **UserPromptSubmit output is dropped.** That doesn't matter: est's hook prints nothing.
- **Adapters must `cd` to the input's `cwd`**, because hooks start in the plugin root.

## Checked by hand: honest-estimates

On 2026-12-06 with Copilot CLI 1.0.121, the plugin loaded with `--plugin-dir` from the branch of #25, and a temporary state folder:
- A first version read the transcript's last final answer at once. It let the first bare "This will take 2-3 weeks." through and blocked the next, harmless reply for the previous one. The adapter now waits for this turn's answer.
- With the fix, "This will take 2-3 weeks." was blocked once with `est check`'s reason; the agent ran `est plan` and answered with its breakdown, which went through. A plain reply before it was not blocked.
- An Agent task started before a turn and closed after it recorded its time (1 min, 1 session). `est doctor` printed `hooks: copilot, last ran 37 s ago` and the note to use `est report`.
- `/exit` ran the SessionEnd hook (`hooks.tsv` updated).
- The end-of-turn report line was not shown, as expected; `est report` listed the task as `miss` next to its range.

## Checked by hand: no-zombies

On 2026-12-06 with Copilot CLI 1.0.121, the plugin loaded with `--plugin-dir` from the branch of #26, a temporary state folder, and a Decoy `http.server` on port 8766 started outside the agent:
- Copilot showed the rewritten command (`... nz run -- bash -c 'nohup python3 -m http.server 8765 ...'`) in its approval prompt before running it. Before the first one it also asked for path access to `bin/nz`, which is outside the project.
- The detached server on 8765 was in the Ledger as Owned; `nz report` listed it, and the Decoy only as a Suspect.
- `sleep 900` was denied by no-zombies.
- After `/exit`, port 8765 was free, the session's Ledger was gone, and the Decoy still listened on 8766.
- The end-of-turn report line is not shown on Copilot, as expected.

## Checked by hand: skill text

On 2026-12-06 (#37), asked to run `est report` and `nz report`, the agent on Claude Code, Copilot CLI 1.0.121 and Codex 0.174.0 each found both CLIs from the skill text: two folders above the SKILL.md whose folder the host gives it.
