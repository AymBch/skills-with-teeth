# no-zombies

> **Beta.** It works and is tested on macOS and Linux, but commands and messages may change before 1.0. Feedback is welcome in the [issues](https://github.com/AymBch/skills-with-teeth/issues).

Your coding agent starts dev servers, watchers, background jobs, `sleep` timers, containers and temp dirs, and leaves them running. no-zombies records everything the agent starts and removes it when the session ends. It never touches what you started yourself without asking.

## What it does

Agents leave things running. Over a long day they pile up. In one real case, leftovers used up the local ports until every localhost connection on the machine failed, the agent's own included, and only a reboot fixed it. In another, test runs left queue workers, a dashboard on a fixed port and half-hour timers behind them. You can't clean up safely by hand, because you don't know what the agent started: killing by name or port also hits your own servers.

no-zombies writes a **Ledger** of what the agent starts, with proof of identity. At session end, the agent's **Zombies** are removed. Anything not in the Ledger is a **Suspect**: listed with its evidence, and killed only after your yes.

- **Owned**: the agent started it. Removed at session end. A crashed or killed session is cleaned up at the next session start (the **Sweep**).
- **Kept**: left running on purpose past the session, with a stated reason, and listed until released.
- **Suspect**: looks like a leak but isn't in the Ledger. Never killed without asking.

## When it acts

| Moment                    | What happens                                                                                                                                                                                              |
| ------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Before each shell command | The command is recorded in the Ledger. The worst patterns are blocked with a safe rewrite: waits that match themselves (`until ! pgrep -f X`), `sleep` over 10 minutes, waiting loops with no time bound. |
| End of each turn          | A one-line report if something needs attention: what is still running, or local sockets running low. Nothing when all is fine.                                                                            |
| Session end               | The agent's Owned resources are removed.                                                                                                                                                                  |
| Session start             | The Sweep cleans up after a session that crashed or was killed.                                                                                                                                           |

Only you can allow a blocked pattern, in your home config or with `NZ_ALLOW`. The agent and a cloned repo can't.

Headless mode (Claude Code only: `claude -p`, the Agent SDK, CI): the end-of-turn report is not printed. `NZ_MODE=interactive|headless` overrides the detection.

## Install

In Claude Code:

```
/plugin marketplace add AymBch/skills-with-teeth
/plugin install no-zombies@skills-with-teeth
```

In Codex CLI:

```
codex plugin marketplace add AymBch/skills-with-teeth
codex plugin add no-zombies@skills-with-teeth
```

Then start `codex` and trust the plugin's hooks when it asks (or in `/hooks`). Codex runs no plugin hook until you do, and asks again after every update of the plugin.

In Copilot CLI:

```
copilot plugin marketplace add AymBch/skills-with-teeth
copilot plugin install no-zombies@skills-with-teeth
```

Nothing else to install: bash (the 3.2 that macOS ships is enough) and standard tools. Then ask your agent to "run nz doctor" (from a clone of this repo: `plugins/no-zombies/bin/nz doctor`). It says which agent's hooks ran last ("none seen yet" after a message means they are not running) and that the Ledger dir is private.

## It's working if

- You end a session where the agent started a dev server, and the port is free afterwards.
- A server you started yourself in another terminal is still running after the agent's session ends.
- The agent writes `until ! pgrep -f my-server` and gets a deny with a `Fix:` line instead of a loop that never ends.
- When something is left over, the end of a turn shows one report line; when nothing is, there is no line at all.
- The agent asks before killing anything it lists as a Suspect.

## Demo: before and after

The same Leak fixture (a dev server on a port, `sleep 1800` and a background child), next to a Decoy process started outside `nz`:

|                                   | Without no-zombies | With no-zombies |
| --------------------------------- | ------------------ | --------------- |
| Dev server after the session      | still running      | gone            |
| `sleep 1800` and background child | still running      | gone            |
| Your own Decoy process            | running            | running         |

A script runs the fixture to make the recording, so it can be rebuilt and can't drift from what the tests prove: [`tests/demo.sh`](tests/demo.sh). See [`docs/demo/`](../../docs/demo/README.md).

## How it compares

Other tools clean up after the fact by guessing: no parent, no TTY, a familiar name or port. no-zombies records what the agent started, so it knows.

|                                           | zclean   | cc-reaper | devclean | orphan-reaper | no-zombies                |
| ----------------------------------------- | -------- | --------- | -------- | ------------- | ------------------------- |
| Cleans up leftovers                       | yes      | yes       | yes      | yes           | yes                       |
| Finds them by                             | guessing | guessing  | guessing | guessing      | a Ledger written at start |
| Blocks bad patterns before they run       | no       | no        | no       | no            | yes                       |
| Proves it leaves your own processes alone | no       | no        | no       | no            | yes (a Decoy in CI)       |
| Containers and temp dirs                  | varies   | varies    | varies   | varies        | yes                       |

This table reflects our reading of each project's README when we wrote it; those tools change, and some do more than the row says. Check them, and open an issue if we got one wrong. Those tools may be a better fit if you want a cleaner for processes you started by hand, or you need Windows.

## Limits

- On macOS, the session marker can't be read from Apple system binaries such as `sleep` and `bash`. A detached one of those is a Suspect, not Owned, so `nz clean` leaves it alone and asks you ([ADR 0010](../../docs/adr/0010-macos-unreadable-env-means-suspect.md)). On Linux every process of your user is readable.
- macOS `mktemp` ignores `TMPDIR`, even with `-t`. Only tools that honour `TMPDIR` (an explicit `"$TMPDIR/..."` template, Python `tempfile`, Node `os.tmpdir`) land in the session temp dir.
- Git worktrees are reported, never deleted.
- On Copilot CLI, the end-of-turn report line is not shown: Copilot drops it. Run `nz report` to see what is still running; from your own terminal it lists every session's. Copilot still asks before each rewritten command, as it would for the original, and asks once per session for access to the plugin's `nz`, which lives outside your project.
- On Codex, commands are checked and the worst patterns denied, but not recorded: Codex can only rewrite a command by also approving it, which would skip your approval prompt. What the agent leaves running shows in `nz report` as a Suspect, for you to decide.
- On Codex, `NZ_ALLOW` set in your shell doesn't reach the hooks. Allow a rule in `~/.config/no-zombies/config` instead.
- On Copilot CLI, session-end cleanup runs on after Copilot exits, since Copilot gives the hook about 2 seconds. If Copilot is killed instead of closed, no cleanup runs then, and the next session's Sweep does it.

## Out of scope

- Native Windows (PRs welcome; WSL counts as Linux).
- Deleting git worktrees.
- Cleaning up browser profiles (browser processes are covered as processes).
- Remote, ssh and Kubernetes resources.
- Stopping runaway agent threads by token or time budget.

## Changelog

Each release is listed in `CHANGELOG.md` in this folder, from the first release on. The design is in [`docs/spec/no-zombies.md`](../../docs/spec/no-zombies.md).
