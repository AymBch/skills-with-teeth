# 0005: Ship each skill as its own Claude Code plugin from one repo

2026-12-02. Status: accepted.

The pack enforces rules with hooks, and a skill without its hooks is just prompt text. Claude Code plugins install skills and hooks together, so the rules are active from the moment of install, and no script ever edits the user's `settings.json`. We decided that each skill is its own plugin under `plugins/<skill>/`, and a single marketplace file at the repo root lists them all. We rejected one plugin for the whole pack, because users should be able to take one skill without accepting every hook. We rejected one repo per skill, because CI, docs and shared test helpers belong in one place. The cost is that plugin paths and names become public install commands we can't rename lightly. Other hosts (Codex, OpenCode) need their own install path later.
