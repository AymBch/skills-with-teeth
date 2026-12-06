---
"no-zombies": minor
---

Works in Codex CLI, once you trust the plugin's hooks in `/hooks`: the worst waiting patterns are blocked there too. Codex can't rewrite a command without skipping your approval prompt, so commands aren't recorded there; what the agent leaves running shows in `nz report` as a Suspect.
