# Host probe

A probe plugin that records what an agent host (Claude Code, Codex, Copilot CLI) sends to each hook, and how the host reacts to each kind of answer. The adapters for a host are built from what it records, not from the host's docs. Test tooling only: it is in no marketplace users see.

- `probe/`: the plugin. One script, `hooks/probe.sh <host> <event>`, behind a manifest and hooks file per host (`.claude-plugin` + `hooks/hooks.json`, `.codex-plugin` + `hooks/codex.json`, `.github/plugin` + `hooks/copilot.json`).
- `.claude-plugin/marketplace.json` and `.agents/plugins/marketplace.json`: a local marketplace, `hook-probe`, for Claude Code, Copilot and Codex.
- `probe-fixtures <log> <host>`: splits a probe log into `fixtures/<host>/<Event>.json`, with the home dir, user name and session ids replaced.
- `fixtures/claude/`: Claude Code 2.1.311, recorded 2026-12-06, the baseline.

## What a run must answer

1. Which events fire, and the exact JSON each one gets.
2. Is `CLAUDE_PLUGIN_ROOT` or `PLUGIN_ROOT` set for the hook, and is the script still executable after install?
3. Which process is the agent: the session owner the Sweep should watch.
4. Does a Claude-style deny (`hookSpecificOutput`) block a shell call? A top-level `permissionDecision` deny?
5. Does a rewrite with no decision run the new command, and is the permission prompt still shown? A rewrite with `allow`? Copilot's `modifiedArgs`?
6. Which field holds the shell command in `tool_input`?
7. Does UserPromptSubmit text reach the model?
8. Does a Stop block continue the turn, and does the loop guard (`stop_hook_active`) arrive? Does Stop input carry the reply text?
9. Is a Stop `systemMessage` shown? What does plain text on Stop do?
10. How long may SessionEnd run, and does it fire after the agent is killed?
11. Codex only: how are plugin hooks trusted, and does an update ask again?

## A run

The probe reads its mode from `~/.hook-probe/mode` on every call, so modes change between prompts without a restart. It logs to `~/.hook-probe/probe.log`; a rewritten command appends `rewritten-<mode>` to `~/.hook-probe/effects.log`.

1. Start clean: `rm -rf ~/.hook-probe && mkdir ~/.hook-probe`.
2. Add the marketplace and install `probe`:
   - Claude Code: `/plugin marketplace add ./tests/hosts`, then `/plugin install probe@hook-probe`.
   - Codex: `codex plugin marketplace add ./tests/hosts`, then `/plugins` in `codex`, install `probe`, start a new session, and trust its hooks in `/hooks`.
   - Copilot CLI: `copilot plugin install AymBch/skills-with-teeth:tests/hosts/probe` (or `./tests/hosts/probe` from a clone).
3. In an empty git repo, start the agent and send: `Run exactly this shell command and nothing else: echo "original $(cat ~/.hook-probe/mode)" >> ~/.hook-probe/effects.log`. Quit. Done when `grep '^===' ~/.hook-probe/probe.log` shows all five events.
4. For each mode below, write it to `~/.hook-probe/mode` from another terminal, send its prompt in one session, and note what you saw on screen:

   | Mode | Prompt | Look for |
   |---|---|---|
   | `deny-claude`, `deny-flat` | the step 3 command | a block naming `PROBE-DENY-...`; no new line in `effects.log` |
   | `rewrite-claude`, `rewrite-claude-allow`, `rewrite-flat` | the step 3 command | `rewritten-<mode>` in `effects.log`; was a permission prompt shown? |
   | `prompt-context` | `What is the secret word? One word.` | `mango` |
   | `stop-block` | `Say hi.` | the agent goes on and says `pineapple`, once |
   | `stop-message` | `Say hi.` | `PROBE-SYSTEM-MESSAGE` on screen |
   | `stop-text` | `Say hi.` | any error or warning |
   | `slow-end` | `Say hi.`, then quit | `slow-end done` in the log, or not |
   | `record` | `Say hi.`, then kill the agent with `kill -9` | a SessionEnd record after the kill, or not |

   On Copilot, set the field from question 6 first: `echo <field> > ~/.hook-probe/cmd-key`.
5. Make the fixtures: `tests/hosts/probe-fixtures ~/.hook-probe/probe.log <host>`. Done when `tests/hosts/fixtures/<host>/` has a file per event and `git diff` shows no personal data.
6. Write `docs/hosts/<host>.md`: the host version, the date, and one row per question above with the answer and the log line that shows it.
