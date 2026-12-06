# Codex CLI: what the hook probe found

Recorded on 2026-12-06 with Codex CLI 0.174.0 on macOS, using the probe in [`tests/hosts/`](../../tests/hosts/README.md). Every answer comes from a probe log line or what Codex printed on screen. Its fixtures are in `tests/hosts/fixtures/codex/`. Re-run the probe after a Codex upgrade; a later version may differ.

## Answers

| # | Question | Answer on Codex 0.174.0 | Evidence |
|---|---|---|---|
| 1 | Which events fire, with what JSON? | All five. Codex reads `.codex-plugin/plugin.json` before the Claude manifest, so its own hooks file runs. SessionStart fires at the first prompt, not when the window opens. Input matches Claude Code's, plus `model` and `turn_id`; `source` is `startup`. | Log lines say `host=codex`; fixtures. |
| 2 | Plugin root set? Exec bit kept? | `PLUGIN_ROOT` and `CLAUDE_PLUGIN_ROOT` both point at the installed copy, with `PLUGIN_DATA` and `CLAUDE_PLUGIN_DATA`. The install copies to `~/.codex/plugins/cache/<marketplace>/<plugin>/<version>/` and keeps `-rwxr-xr-x`. The hook's working dir is the project. | `env` and `self` sections of every record. |
| 3 | Which process is the agent? | Not the Codex window. Every hook's parent is one shared `codex app-server` daemon (parent pid 1), which serves all sessions and keeps running after the window closes. Hooks get the daemon's environment, not the window's. | `ptree`: `bash probe.sh` → `codex app-server --listen unix://` → pid 1. |
| 4 | Does a deny block? | The Claude shape blocks (`hookSpecificOutput.permissionDecision: "deny"`); Codex shows "Blocked by hook" and the reason. A top-level `permissionDecision` is "invalid pre-tool-use JSON output", and the command runs. | `deny-claude`: no line in `effects.log`. `deny-flat`: `original deny-flat`. |
| 5 | Does a rewrite run? Is the prompt still shown? | Only with `permissionDecision: "allow"`. Without it: "PreToolUse hook returned updatedInput without permissionDecision:allow", and the original runs. `allow` alone is "unsupported". With `allow`, the rewritten command still runs in the sandbox, but the approval prompt is skipped. A write outside the project failed with "Operation not permitted"; without the hook, that same write showed "Would you like to run the following command?". | `effects.log`: `original rewrite-claude`, `rewritten-rewrite-claude-allow`. `rewrite-allow-outside`: "Operation not permitted", no prompt. |
| 6 | Shell command field? | `tool_name` is `Bash`; the command is `tool_input.command`. | PreToolUse fixture. |
| 7 | Does UserPromptSubmit text reach the model? | Yes. | `prompt-context`: answered `mango`. |
| 8 | Stop block, loop guard, reply text? | A block continues the turn once; the next Stop has `stop_hook_active: true`. The reply is in `last_assistant_message`. | `stop-block`: `pineapple`. Stop records. |
| 9 | Stop `systemMessage`? Plain text? | `systemMessage` is shown ("Hook · PROBE-SYSTEM-MESSAGE"). Plain text is "invalid stop hook JSON output" and is ignored. | Screen. |
| 10 | SessionEnd limits; after a kill? | Fires 1 to 2 minutes after the window closes (by `/quit` or a killed terminal), with `reason: "other"`, because the daemon ends the session. The hook is stopped at the 3 s limit. After `kill -9` of the window: no SessionEnd within 10 minutes (Codex docs: an idle session ends after 30 minutes). | `slow-end start` with no `done`. Killed session: no SessionEnd record. |
| 11 | Trust, and after an update? | A new or changed plugin's hooks don't run until trusted: "Hooks need review. 5 hooks are new or changed. Hooks can run outside the sandbox after you trust them." Trust all from that screen or `/hooks`. After an update, the hooks stop at once, mid-session ("plugin contents changed; hook approval required"), and the call goes through. They run again only after a new session asks for review and the user trusts them. | Screen, after `codex plugin add` of a changed probe. |

Also seen:
- `codex plugin add probe@hook-probe` installs from the command line, without `/plugins`.
- Codex lists both plugins from this repo's `.claude-plugin/marketplace.json` as it is (`codex plugin marketplace add AymBch/skills-with-teeth`). It needs no `policy` or `category` fields and shows no version.

## What this means for the adapters

- **no-zombies can't rewrite on Codex.** A rewrite needs `allow`, and `allow` skips the user's approval prompt (ADR 0007, spec #18). Codex keeps the deny rules in the Claude shape. The agent's processes are found as Suspects and by the Sweep.
- **The session owner can't be the hook's parent.** The parent is the shared daemon, which outlives every session. A Codex session needs another liveness signal; SessionEnd and the Sweep cover a closed window, but not a killed one before the 30-minute idle end.
- **`NZ_ALLOW` set in the user's shell doesn't reach the hooks**: they get the daemon's environment. The home config is the override that works.
- **honest-estimates ports as it is**: the reply text, the Stop block, `systemMessage` and UserPromptSubmit all behave as on Claude Code. Session end comes late and in 3 s, so timing is closed by the next session's tick.
- **Doctors must explain trust**, including that every plugin update turns the hooks off until the user trusts them again.

## Checked by hand: no-zombies

On 2026-12-06 with Codex CLI 0.174.0, the plugin installed from a local marketplace on the branch of #24, a temporary state folder, and a Decoy `http.server` on port 8766 started outside the agent:
- Codex asked to review the plugin's 4 hooks; they ran only after "Trust all".
- `sleep 900` showed "Blocked by hook" with no-zombies' reason and `Fix:` line. The Allow line still offered `export NZ_ALLOW`, which can't reach Codex hooks; on Codex it now names only the home config.
- A request to start `nohup python3 -m http.server 8765 &` got no answer from the PreToolUse hook, so nothing was rewritten or recorded. Codex's sandbox ended the server with the command.
- The session owner recorded by SessionStart was the `codex app-server` daemon. `nz doctor` printed `hooks: codex, last ran 33 s ago` and the three Codex lines. `nz report` listed the Decoy only as a Suspect.
- Asked to run `nz report`, the agent found `nz` from the skill text (two folders above its SKILL.md) but got "NZ_SESSION is unset": no command carries a session on Codex. Fixed in #37: with no session, `nz report` lists every session's Ledger. Inside Codex's sandbox the agent's report listed no Suspects and 0 sockets; run it from your own terminal to see them.
