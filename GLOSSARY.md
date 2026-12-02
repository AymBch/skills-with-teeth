# skills-with-teeth

A public skill pack for AI coding agents about reliability and security, where hooks and scripts enforce each skill's rules instead of prompt text alone.

## Language

**Zombie**:
A resource an agent started and left running or lying around after it was needed: a process (server, watcher, timer, waiting loop), a docker container or a temp dir.
_Avoid_: Orphan (only one kind of zombie), leak, runaway

**Ledger**:
The on-disk record of every resource an agent session started, with enough identity (PID plus start time, process group, container id, path) to prove it is the same resource later.
_Avoid_: Registry, PID file, tracker

**Owned**:
A resource that is in the Ledger and still matches its recorded identity. Only Owned resources are cleaned up without asking.
_Avoid_: Ours, tracked

**Suspect**:
A resource that looks like a Zombie but is not Owned, such as a parentless dev server on a common port. It is shown to the user and touched only after a yes.
_Avoid_: Unknown, orphan

**Kept**:
An Owned resource the agent or user chose to leave running past the session, with a reason. It is not cleaned up but is listed in every report until released.
_Avoid_: Pinned, whitelisted, detached

**Sweep**:
The cleanup at session start of Ledgers left by sessions that ended without cleaning up (crash, kill, reboot).
_Avoid_: Reap, GC

## Proof

**Leak fixture**:
A small scripted task that makes Zombies on purpose, so a test can check that a skill removes them or blocks them.
_Avoid_: Scenario, mock task

**Decoy**:
A resource started as if by the user during a Leak fixture, which a skill must leave untouched. It is the proof of the safety rule.
_Avoid_: Control process, bystander
