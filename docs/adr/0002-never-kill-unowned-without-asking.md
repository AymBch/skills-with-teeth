# 0002: Clean up Owned resources only; ask before touching a Suspect

2026-12-02. Status: accepted.

A cleanup tool that kills the wrong process loses the user's trust and their work at once. We decided that no-zombies removes a resource without asking only when it is Owned: it is in the Ledger and still matches its recorded identity, including PID start time, so a reused PID never counts. Anything that only looks like a leak is a Suspect. It is listed with its evidence and removed only after the user says yes. We rejected auto-killing heuristic orphans, which is what most existing tools do, because guesses by name and port hit user-started servers. The cost is that leaks from before installation, or from commands the wrapper could not see, stay put until a human answers. In v1 git worktrees are only reported, never removed, because they can hold uncommitted work.
