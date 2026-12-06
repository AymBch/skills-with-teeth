# skills-with-teeth

Skills for AI coding agents about reliability and security. Hooks and scripts enforce each skill's rules, not prompt text alone. MIT licensed and public: everything you write here is read by strangers.

## Layout
- `plugins/<skill>/`: one plugin per skill: a manifest per agent host (`.claude-plugin/`, `.codex-plugin/`, `.github/plugin/`; ADR 0016), `skills/` (SKILL.md), `hooks/` (thin host adapters, one hooks file per host), `bin/` (the skill's CLI, where all logic lives), `tests/`.
- `.claude-plugin/marketplace.json`: lists every plugin, with no versions. After touching it or a `plugin.json`, run `scripts/validate-manifests` (CI runs it too).
- `docs/spec/<skill>.md`: what a skill must do. Read it before you change a skill.
- `docs/adr/NNNN-*.md`: hard-to-reverse decisions. Don't undo one silently; write a new ADR that supersedes it.
- `docs/agents/issue-tracker.md`: how specs and tickets live in GitHub issues; read it before you publish, pick up or close one.
- `GLOSSARY.md`: the project's words (Zombie, Ledger, Owned, Suspect, …). Use them as defined in code, docs and messages; add a term only once it is settled. Keep it under 60 lines.

## Code rules
- Bash compatible with macOS bash 3.2 (ADR 0004): no associative arrays, `mapfile`, `${var,,}` or `|&`. Standard tools only (`ps`, `lsof`, `kill`, `awk`, `sed`); no `jq`, Python or Node at runtime.
- Handle BSD and GNU differences (`ps`, `sed -i`, `date`, `stat`) inside the CLI, never in callers.
- Logic goes in the skill's CLI; hooks only translate host JSON to CLI calls and back (ADR 0008).
- `shellcheck` must pass on every script.

## Versions
- A PR that changes `plugins/<skill>/` adds a change note: `.changeset/<slug>.md` with frontmatter `"<skill>": patch|minor|major` and one or two lines for users. `npx changeset add --empty` when no user sees the change. CI fails without one.
- A plugin below `1.0.0` is Beta: its `plugin.json` and `marketplace.json` descriptions start with `Beta: `, and leaving Beta is a major change note to `1.0.0`. `scripts/check-beta` enforces it in CI.
- Never edit a version by hand: merging the "chore: version plugins" PR bumps `plugins/<skill>/package.json`, `plugin.json` (via `scripts/sync-plugin-versions`) and `CHANGELOG.md` (ADR 0015).

## Tests
- bats-core, run in CI on macOS and Linux. Test through the CLI and the hook's JSON in/out, not internals.
- A behaviour change comes with a test that failed before it. Leak fixtures must clean up after themselves even when a test fails.
- Never kill or touch processes, containers or files a test didn't create.

## Public repo hygiene
- No secrets, tokens, emails, personal names, home-directory paths or names of private projects, in code, docs, tests or commit messages.
- Describe real incidents in general terms.
- Local-only notes go in `AGENTS.local.md` (gitignored).
