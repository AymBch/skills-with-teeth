---
"no-zombies": patch
---

`gh run list|view`, `gh pr list|view` and `gh repo view` are no longer wrapped when they stand alone, so a sandbox rule that lets these commands reach GitHub works with no-zombies on.
