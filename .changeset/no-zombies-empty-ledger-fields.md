---
"no-zombies": patch
---

An empty field in a Ledger line (an empty command, say) no longer shifts the fields after it, so `nz clean`, `nz report`, `nz keep`/`nz release` and the session temp dir read that line correctly.
