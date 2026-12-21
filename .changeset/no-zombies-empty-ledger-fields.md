---
"no-zombies": patch
---

An empty field in a Ledger line (an empty command, say) no longer shifts the fields after it, so `nz clean`, `nz report` (worktrees included), `nz keep`/`nz release` and the session temp dir read that line correctly. A command holding a raw `\037` character is now escaped in the Ledger too, so it cannot split its line either.
