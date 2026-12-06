---
"no-zombies": minor
---

Works in Copilot CLI: commands are recorded and the worst waiting patterns are blocked there too, and the agent's leftovers are cleaned at session end. Copilot doesn't show the end-of-turn line, so run `nz report` to see what is still running. `nz doctor` now says which agent's hooks ran last.
