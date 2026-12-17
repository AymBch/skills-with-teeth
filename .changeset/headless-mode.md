---
"no-zombies": minor
"honest-estimates": minor
"no-homework": minor
---

Headless mode, Claude Code only (`claude -p`, the Agent SDK, CI): each plugin detects it and adjusts its Stop hook. no-zombies prints no end-of-turn report, honest-estimates never blocks a reply and still measures time, no-homework lets a Handoff through. Each has a `mode` command and a variable (`NZ_MODE`, `EST_MODE`, `HW_MODE`) that overrides detection; the Track record gains a `mode` column.
