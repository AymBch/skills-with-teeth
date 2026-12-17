---
"honest-estimates": minor
---

In a headless Claude Code session (`claude -p`, the Agent SDK, CI) the Stop hook never blocks a reply and prints nothing, but still measures agent time. New `est mode` prints the detected mode; `EST_MODE=interactive|headless` overrides it.
