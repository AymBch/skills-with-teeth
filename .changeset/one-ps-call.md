---
"no-zombies": patch
---

On macOS a wrapped command is much faster: one `ps` call finds its background processes, where there was one call for each running process.
