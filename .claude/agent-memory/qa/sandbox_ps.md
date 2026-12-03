---
name: sandbox-ps-blocked
description: In the Bash sandbox `ps` is denied, so ~40 of 84 no-zombies bats tests fail with "could not record the command in the Ledger"
metadata:
  type: project
---

`ps` returns "operation not permitted" in the sandbox. Every no-zombies test that uses `nz run` or the session owner fails (clean, docker stubs, hooks, report, keep, sweep). Real docker tests skip (no daemon).

**Why:** the failures are environmental, not caused by the change under test.
**How to apply:** probe `ps -o lstart= -p $$` first; if it fails, report the failing suites as environmental and do not blame the diff. Also `bin/kit-suite-host` may be absent in the worktree.
