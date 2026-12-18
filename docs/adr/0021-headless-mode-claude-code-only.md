# 0021: Headless mode is read from Claude Code's entrypoint variable, on Claude Code only, with one override per plugin

2026-12-17. Status: accepted.

A headless run (`claude -p`, an Agent SDK run, the GitHub action) has no person in the chat, so a plugin that blocks Stop or emits a system message there stalls the run. no-zombies, honest-estimates and no-homework therefore detect Headless mode and stop blocking and stop speaking on Stop. The signal is the `CLAUDE_CODE_ENTRYPOINT` environment variable: `sdk-cli`, `sdk-ts`, `sdk-py` and `claude-code-github-action` mean headless; any other value, or none, means interactive. The signal is undocumented. We read it from the shipped Claude Code 2.1.311 binary, not from the docs, and a probe under `claude -p` confirmed that hooks receive `sdk-cli` (see `docs/hosts/claude.md`). The interactive value `cli` was not seen inside a hook, so the rule never depends on it. The risk is that a later Claude Code release renames or drops the values; the probe is the way to re-check after an upgrade.

Detection fails open: on any error, an unset variable or an unknown value, the plugin behaves as interactive, so a detection problem never removes a block the user expects. Each plugin has one override named after its command, with the values `interactive` or `headless`:

- no-zombies: `NZ_MODE`
- honest-estimates: `EST_MODE`
- no-homework: `HW_MODE`

An override beats the signal in both directions, and any other value counts as a detection error, so the session is interactive.

Scope is Claude Code only. Codex and Copilot expose no usable signal to their hooks (`CODEX_NON_INTERACTIVE` exists only in installer snippets, and the `COPILOT_*` names are about paths and updates), so they keep today's behaviour. We rejected three things. A global disable variable: turning a plugin off in the enabled-plugins setting already does that on Claude Code. A CI heuristic (checking `CI` or similar): it guesses, and a wrong guess silences a plugin in a person's session. A config-file override: it adds a second place to look when a session behaves unexpectedly, next to the variable. The cost is that we depend on an undocumented variable and carry the same three-line rule in each plugin, since the plugins share no code.
