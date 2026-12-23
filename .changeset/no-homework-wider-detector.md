---
"no-homework": minor
---

Blocks more plain Handoffs: a line that starts with "Run", "Execute", "Restart" or "Rerun" and a command ("Run the tests:" with a fenced command, "To verify, run X"), and "run X yourself". Codex and Copilot get the two clearest of these forms. "You can run X" is still never blocked, and is now logged as unsure so `hw report` counts it. The tag also works as `[you - reason]` and `[you: reason]`.
