---
"no-homework": patch
---

`hw check` now blocks a tag with an unknown reason, logs a write to your always-mine allowlist as suspicious (also for `~/.config` and `$HOME` spellings), catches "paste the output" and "let me know what it says" next to a command, applies only the strongest patterns without a transcript, and no longer depends on a temp file to read the reply. `hw doctor --host` checks the host's own installed config.
