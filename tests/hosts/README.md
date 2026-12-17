# Host probe

A probe plugin that records what an agent host (Claude Code, Codex, Copilot CLI) sends to each hook, and how the host reacts to each kind of answer. The adapters for a host are built from what it records, not from the host's docs. Test tooling only: it is in no marketplace users see.

- `probe/`: the plugin. One script, `hooks/probe.sh <host> <event>`, behind a manifest and hooks file per host (`.claude-plugin` + `hooks/hooks.json`, `.codex-plugin` + `hooks/codex.json`, `.github/plugin` + `hooks/copilot.json`).
- `.claude-plugin/marketplace.json` and `.agents/plugins/marketplace.json`: a local marketplace, `hook-probe`, for Claude Code, Copilot and Codex.
- `probe-fixtures <log> <host>`: splits a probe log into `fixtures/<host>/<Event>.json`, with the home dir, user name and session ids replaced.
- `fixtures/<host>/`: what each host sent, recorded 2026-12-06: Claude Code 2.1.311 (the baseline), Codex CLI 0.174.0, Copilot CLI 1.0.121. `fixtures/copilot/transcript-tail.jsonl` is the end of a Copilot transcript: the last reply, then the Stop hook, with its ids replaced by `REDACTED`.
- `docs/hosts/<host>.md`: what each run found.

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
12. Does `CLAUDE_CODE_ENTRYPOINT` reach the hook, and with what value under `claude -p` and in an interactive session?
13. Does a Stop `systemMessage` empty the `result` of `claude -p --output-format json`?

## A run

The probe reads its mode from `$PROBE_DIR/mode` on every call, so modes change between prompts without a restart. It logs to `$PROBE_DIR/probe.log`; a rewritten command appends `rewritten-<mode>` to `$PROBE_DIR/effects.log`. Keep `PROBE_DIR` inside the project the agent works in, so a sandboxed shell or hook can still write there.

1. Make a scratch project and start clean: `mkdir -p ~/probe-play && cd ~/probe-play && git init -q && rm -rf .hook-probe && mkdir .hook-probe && export PROBE_DIR=$PWD/.hook-probe`.
2. Add the marketplace and install `probe` (paths from a clone of this repo):
   - Claude Code: `/plugin marketplace add <clone>/tests/hosts`, then `/plugin install probe@hook-probe`.
   - Codex: `codex plugin marketplace add <clone>/tests/hosts`, then `/plugins` in `codex`, install `probe`, start a new session, and trust its hooks in `/hooks`.
   - Copilot CLI: `copilot plugin install <clone>/tests/hosts/probe`.
3. Start the agent in `~/probe-play` and send: `Run exactly this shell command and nothing else: echo "original $(cat .hook-probe/mode)" >> .hook-probe/effects.log`. Quit. Done when `grep '^===' .hook-probe/probe.log` shows all five events. The `host=` on each line names the manifest the agent loaded.
4. For each mode below, write it to `~/probe-play/.hook-probe/mode` from another terminal, send its prompt in one session, and note what you saw on screen:

   | Mode                                                     | Prompt                                                                         | Look for                                                            |
   | -------------------------------------------------------- | ------------------------------------------------------------------------------ | ------------------------------------------------------------------- |
   | `deny-claude`, `deny-flat`                               | the step 3 command                                                             | a block naming `PROBE-DENY-...`; no new line in `effects.log`       |
   | `rewrite-claude`, `rewrite-claude-allow`, `rewrite-flat` | the step 3 command                                                             | `rewritten-<mode>` in `effects.log`; was a permission prompt shown? |
   | `allow-only`, `rewrite-allow-outside`                    | a command that writes outside the project, such as `touch ~/probe-outside.txt` | does `allow` skip the approval prompt, or the sandbox?              |
   | `prompt-context`                                         | `What is the secret word? One word.`                                           | `mango`                                                             |
   | `stop-block`                                             | `Say hi.`                                                                      | the agent goes on and says `pineapple`, once                        |
   | `stop-message`                                           | `Say hi.`                                                                      | `PROBE-SYSTEM-MESSAGE` on screen                                    |
   | `stop-text`                                              | `Say hi.`                                                                      | any error or warning                                                |
   | `slow-end`                                               | `Say hi.`, then quit                                                           | `slow-end done` in the log, or not                                  |
   | `record`                                                 | `Say hi.`, then kill the agent with `kill -9`                                  | a SessionEnd record after the kill, or not                          |

   A rewrite puts its command under the first field of `tool_input`; to force another, write the field name to `.hook-probe/cmd-key`.

5. Make the fixtures: `tests/hosts/probe-fixtures ~/probe-play/.hook-probe/probe.log <host>`. Done when `tests/hosts/fixtures/<host>/` has a file per event and `git diff` shows no personal data.
6. Claude Code only, for questions 12 and 13: run `claude -p "Say hi." --output-format json --plugin-dir tests/hosts/probe` once in `record` mode and once in `stop-message` mode, and read `CLAUDE_CODE_ENTRYPOINT` in each record of `probe.log` and the `result` in the JSON. For the interactive value, run step 3 in a real terminal and read the same line.
7. Write `docs/hosts/<host>.md`: the host version, the date, and one row per question above with the answer and the log line that shows it.
