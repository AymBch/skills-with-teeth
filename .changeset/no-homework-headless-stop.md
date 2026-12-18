---
"no-homework": minor
---

In a headless Claude Code session (`claude -p`, the Agent SDK, CI) the Stop hook lets a reply that ends in a Handoff through and prints nothing, so a queued job can hand work to a later session. Interactive sessions are blocked as before. New `hw mode` prints the detected mode; `HW_MODE=interactive|headless` overrides it.
