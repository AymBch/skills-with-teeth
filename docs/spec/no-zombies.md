---
id: no-zombies
status: settled
---

# no-zombies

## Problem

AI coding agents start things and never clean them up: dev servers, test servers holding ports, watchers, background jobs, `sleep` timers, docker containers and temp dirs. Some waiting loops (`until ! pgrep -f X`) match themselves and never end. Over a long day these pile up. In one real case they used up local ports until every localhost connection on the machine failed, the agent's own connection included, and only a reboot cleared it. In another, test runs left queue workers, a dashboard on a fixed port and half-hour timers running behind them. The user doesn't know what the agent started, so they can't clean up safely. Killing by name or port also hits servers they started themselves.

Existing tools (zclean, cc-reaper, devclean, orphan-reaper, PortScope) clean up after the fact by guessing (no parent, no TTY, a familiar name or port). They don't record what the agent started, they don't block bad patterns, and they don't prove they leave the user's own processes alone.

## Solution

Install the no-zombies plugin, and from then on everything the agent starts is recorded in a Ledger with proof of identity. When the session ends, the agent's Zombies are removed: processes, containers and temp dirs. A crashed or killed session is cleaned up when the next session starts (the Sweep). Anything the agent didn't start is never removed without asking. Things that only look like leaks are listed as Suspects with their evidence. The worst patterns (waits that match themselves, very long sleeps, waiting loops with no time bound) are blocked before they run, and the message gives a safe rewrite. A dev server that should outlive the session is Kept explicitly and stays visible until released. When something needs attention, a short line at the end of a turn says what is still running and warns if local sockets are running out.

## User stories

1. As a developer, I want everything my agent starts to be removed when the session ends, so that my machine doesn't fill up with leftovers.
2. As a developer, I want a server I started myself never to be killed by the cleaner, so that I can trust the tool.
3. As a developer, I want a session that crashed, was killed or was cut off by a reboot to be cleaned up when the next session starts, so that leaks don't outlive the session that made them.
4. As a developer, I want the dev server the agent just started to keep running between turns, so that I can try it in the browser before the next prompt.
5. As a developer, I want to keep a server running after the session with a stated reason, so that long-lived work isn't killed, but I still see it listed until I release it.
6. As a developer, I want likely leaks the tool didn't record to be listed with their evidence and killed only after my yes, so that I can clean up old messes safely.
7. As a developer, I want an agent's `until ! pgrep -f X` loop blocked with a working rewrite, so that it can't wait forever on itself.
8. As a developer, I want `sleep` longer than 10 minutes and waiting loops with no time bound blocked, so that forgotten timers don't pile up.
9. As a developer, I want to allow a blocked pattern for myself through my home config or an env var, so that a real need isn't stuck, while the agent and a cloned repo can't switch the rules off.
10. As a developer, I want containers the agent starts to be labelled and removed at session end, so that docker doesn't fill up with stopped or running leftovers.
11. As a developer, I want temp files the agent makes to land in one session dir that is deleted at the end, so that temp space doesn't grow forever.
12. As a developer, I want git worktrees the agent made to be reported but never deleted, so that uncommitted work is never lost.
13. As a developer, I want a warning when local sockets are close to running out, with the processes holding the most, so that I find the cause before localhost breaks.
14. As a developer, I want nothing printed at the end of a turn when nothing needs attention, so that the report means something when it does appear.
15. As a developer, I want a command that fails inside the wrapper to still run, and the failure to show in the next report, so that the tool never stops my agent from working.
16. As a developer, I want the cleaner to refuse a Ledger that someone else could have written, and to check each process's identity again before killing it, so that a forged entry can't turn it into a way to kill any process.
17. As a developer, I want a reused PID never to be treated as Owned, so that an unrelated process that got the same PID is safe.
18. As a developer on macOS, I want a detached system process whose environment can't be read (a `sleep` timer, a shell loop) listed as a Suspect with its evidence, so that I can remove it with a yes even though macOS hides the proof of ownership.
19. As a developer, I want `nz report` to show what is Owned, Kept and Suspect at any time, so that I can see what my agent left running. Run with no session (from my own terminal, or by the agent on Codex), it lists every session's Ledger.
20. As a developer, I want `nz doctor` to check the install (hooks active, Ledger dir permissions, tools present), so that I know the protection is actually on.
21. As an agent, I want the skill to tell me how to keep a resource and how to read the report, so that I can do the right thing without guessing.
22. As a developer on macOS or Linux (WSL included), I want it to work with no extra installs, so that setup is one plugin install.
23. As a visitor to the repo, I want a before/after demo and an honest comparison with other tools, so that I can decide quickly whether to install it.
24. As a contributor, I want Leak fixtures and a Decoy in CI on macOS and Linux, so that I can change the code without breaking the safety rule.
25. As a future host maintainer (Codex, OpenCode), I want all logic in a host-neutral CLI, so that adding a host means writing one thin adapter.

## Implementation decisions

- **Repo**: `skills-with-teeth`, MIT. Each skill is its own Claude Code plugin with its skill text, hooks, CLI and tests, and one marketplace file at the root lists all plugins (ADR 0005). Nothing in the repo names private projects, private paths or secrets.
- **`nz` CLI** (ADR 0008): all logic lives here. Subcommands: `run` (wrap and record a command), `keep <id> <reason>`, `release <id>`, `report`, `clean` (this session's Owned, not Kept), `sweep` (Ledgers of dead sessions), `doctor` (also says which host's hooks ran last, and what that host needs), `fail <reason>` (hooks only: logs input a hook let through, shown like a wrap failure). This is a public interface and stays stable.
- **Language** (ADR 0004): bash compatible with macOS bash 3.2, using only standard tools (`ps`, `lsof`, `kill`, plus `docker` when present). No `jq`, Python or Node. BSD and GNU differences are handled inside `nz`.
- **Ledger** (ADR 0001): one tab-separated file per session in the user's XDG state dir under `no-zombies`, so it survives a reboot and is never in a project repo. Each entry has: kind (process, container, tempdir, worktree), identity (PID plus start time plus process group / container id / path), the command, the time it started, its state (Owned, Kept with reason). The dir is 0700. `nz` refuses to act on a Ledger that isn't owned by the user or that group or others can write to.
- **Wrapping** (ADR 0001, 0006): the PreToolUse hook on shell commands rewrites each command to run through `nz run`. That puts it in its own process group, records it, and exports a session marker env var. After each command, new processes that carry the marker (read through `/proc` on Linux, `ps -E` on macOS) are added as Owned, which catches `nohup`, `setsid` and self-daemonizing servers. macOS doesn't show the environment of Apple system binaries (`/bin/sleep`, `/bin/bash`), so there a parentless process that started during an `nz run` and whose environment can't be read becomes a Suspect, never Owned (ADR 0010). `docker run` and `docker compose up` get a session label. The session runs with its own `TMPDIR`. Rewrites are small and visible in the hook output. One plain `gh` read command (`run list|view`, `pr list|view`, `repo view`) or one plain `git commit`, with nothing chained, redirected or expanded and not in the background, is left as written: an agent sandbox can let `gh` reach GitHub only when it sees the command itself, a `<name@host>` in a commit message looks like a redirect once it is quoted again, and neither leaves anything to clean up.
- **Fail modes** (ADR 0007): if wrapping fails, the command runs unwrapped, and the failure is logged and shown in the next Stop report. Prevention denies always fail closed.
- **Prevention rules** (PreToolUse deny, with a safe rewrite in the message): `pgrep -f`/`pkill -f` patterns that the calling shell's own command line matches; `sleep` longer than 10 minutes; `until`/`while` waiting loops with no `timeout` or count bound. Only the user can override a rule, through the home-dir config or `NZ_ALLOW=<rule>`. Project-level config is ignored (ADR 0009).
- **Cleanup timing** (ADR 0003): the SessionEnd hook runs `clean`, the SessionStart hook runs `sweep`, and the Stop hook runs a quiet `report`. The report prints one line only when something is Owned or Kept and still running, a wrap failed, or socket health is past its limit.
- **Kill method**: SIGTERM to the process group, wait 5 s, then SIGKILL. Containers: `docker stop -t 5`, then `rm`. Temp dirs: delete only the exact recorded path, and keep it while a Kept resource still uses it. Before every kill, check the PID's start time again and, where readable, the session marker. A mismatch means the entry is dropped, never killed.
- **Safety rule** (ADR 0002): only Owned resources are removed without asking. A Suspect is the current user's process with PPID 1 and no TTY that listens on a port or matches the short list (dev servers, watchers, `sleep`, `pgrep`/`pkill` loops), or a container with no session label that was created while a session was running, or (macOS) a parentless process that started during an `nz run` and whose environment can't be read. Suspects are listed with their evidence and removed only after an explicit yes. Root's and other users' processes are never touched. Worktrees are reported only.
- **Socket health**: the report counts TCP states (TIME_WAIT, ESTABLISHED) and the top processes by socket count, and warns past a limit that the user can configure. It never blocks.
- **Skill text**: tells the agent when to `keep` (with a reason), how to read the report, that blocked patterns come with a rewrite to use, and never to kill Suspects without the user's yes.
- **Hosts** (ADR 0016): Claude Code (`hooks/hooks.json`) and Copilot CLI (`hooks/copilot.json`) run the same adapters; the host name is the adapter's first argument and reaches `nz` as `NZ_HOST`. Copilot CLI takes the same answers (`docs/hosts/copilot.md`): a rewrite with no `permissionDecision` runs and keeps its approval prompt, the Claude-shape deny blocks, and each hook's parent is the copilot process, the session owner. Two differences: Copilot does not show `systemMessage`, so the Stop report is only in `nz report`; and it stops the SessionEnd hook about 2 s in, so there `clean` runs detached in its own process group. Codex CLI (`hooks/codex.json`) runs them too (`docs/hosts/codex.md`), with three differences. It applies a rewrite only with `permissionDecision: "allow"`, which skips the user's approval prompt, so on Codex the PreToolUse adapter only denies, and nothing is recorded; the agent's processes are found as Suspects. Each hook's parent is Codex's shared app-server daemon, recorded as the session owner: it outlives every session, so the Sweep never cleans a live Codex session, and SessionEnd (1–2 min after the window closes, 3 s to run, detached `clean`) cleans a closed one. Hooks get the daemon's environment, so `NZ_ALLOW` from the user's shell doesn't reach them; the home config does. Input that is not JSON is let through on every host and logged.
- **Platforms**: macOS and Linux, with WSL counted as Linux. Native Windows is out, and PRs are welcome.
- **README**: headline "Agent skills with teeth: rules your agent can't ignore, because hooks enforce them." Then the incident story told in general terms, the before/after demo built from the Leak fixtures, install in one command, and an honest comparison table against zclean, cc-reaper, devclean and orphan-reaper.

## Testing decisions

- **Seam**: the `nz` CLI, driven by Leak fixtures, plus the hook adapter tested as JSON in and JSON out. `nz` holds all the behaviour, and testing it needs no agent session.
- **Leak fixtures** (bats-core, installed in CI only, runs on macOS and Linux): a dev server on a port, `sleep 1800`, a self-matching wait loop, a `nohup`/`setsid` daemon, a container, a temp dir, a worktree, plus a Decoy server started outside `nz`. Each test checks behaviour at the seam: after `clean`, no Owned resource is left; the Decoy is untouched; Kept survives and is listed; the worktree is reported and still exists; blocked patterns are denied with a rewrite; an allowed pattern passes; a reused PID (start time changed) is not killed; a Ledger that others can write is refused; a Ledger from a "crashed" session is cleaned by `sweep`; a broken wrap still runs the command and is reported.
- **Demo**: the README's before/after recording is made from the same fixtures, so it can't drift from what CI proves.
- **Prior art**: none. This is the first skill in the repo.

## Out of scope

- Native Windows.
- Deleting git worktrees (v1 only reports them).
- Cleaning up browser profiles (browser processes are covered as processes).
- An OpenCode adapter (later, on top of `nz`).
- Remote, ssh and Kubernetes resources.
- Stopping runaway agent threads by token or time budget (a different problem; runaway-stopper covers one platform's version of it).

## Open questions

None.
