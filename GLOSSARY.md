# skills-with-teeth

A public skill pack for AI coding agents about reliability and security, where hooks and scripts enforce each skill's rules instead of prompt text alone.

## Language

**Zombie**: A resource an agent started and left running or lying around after it was needed: a process (server, watcher, timer, waiting loop), a docker container or a temp dir.
_Avoid_: Orphan (only one kind of zombie), leak, runaway

**Ledger**: The on-disk record of every resource an agent session started, with enough identity (PID plus start time, process group, container id, path) to prove it is the same resource later.
_Avoid_: Registry, PID file, tracker

**Owned**: A resource that is in the Ledger and still matches its recorded identity. Only Owned resources are cleaned up without asking.
_Avoid_: Ours, tracked

**Suspect**: A resource that looks like a Zombie but is not Owned, such as a parentless dev server on a common port. It is shown to the user and touched only after a yes.
_Avoid_: Unknown, orphan

**Kept**: An Owned resource the agent or user chose to leave running past the session, with a reason. It is not cleaned up but is listed in every report until released.
_Avoid_: Pinned, whitelisted, detached

**Sweep**: The cleanup at session start of Ledgers left by sessions that ended without cleaning up (crash, kill, reboot).
_Avoid_: Reap, GC

## Estimates

**Agent time**: How long an agent works on a task on its own, as wall-clock hours plus the number of sessions; parallel agents count once.
_Avoid_: Dev time, effort

**Human time**: How long a person spends on a task: doing it, reviewing, deciding or approving. It is usually the bottleneck once the agent is fast.
_Avoid_: Manual time, overhead

**Wait time**: Calendar time on a task that nobody works on: a permit, a delivery, an app store review. Every task is tagged Agent, Human or Wait.
_Avoid_: Idle time, blocked time, lead time

**Track record**: The per-user list of past estimates next to the real time each task took. New estimates are built from it; numbers it does not back are shown as defaults or guesses.
_Avoid_: Ledger (that is no-zombies), history, calibration

## Proof

**Leak fixture**: A small scripted task that makes Zombies on purpose, so a test can check that a skill removes them or blocks them.
_Avoid_: Scenario, mock task

**Decoy**: A resource started as if by the user during a Leak fixture, which a skill must leave untouched. It is the proof of the safety rule.
_Avoid_: Control process, bystander

## Handoffs

**Handoff**: A step the agent gives the user instead of doing it. It is an action in the world (run, open, paste, install, restart, click, enable); a question for information or a decision is not a Handoff.
_Avoid_: Homework (only the plugin name), to-do, delegation

**Handoff log**: The per-user record of checked replies, one row each, with a status (blocked, tagged, unsure, suspicious, exempt, clean) and the Handoff's reason.
_Avoid_: Ledger (that is no-zombies), Track record (that is honest-estimates), history

## Modes

**Headless mode**: A Claude Code session with no person in the chat (`claude -p`, an Agent SDK run, the GitHub action), read from the `CLAUDE_CODE_ENTRYPOINT` variable. The plugins never block or speak on Stop in it. Anything unclear counts as interactive.
_Avoid_: Non-interactive, batch mode, CI mode
