# Agent skills with teeth: rules your agent can't ignore, because hooks enforce them.

Skills for AI coding agents about reliability and security. Each skill ships hooks and a CLI that enforce its rules, not only prompt text. MIT licensed.

## no-zombies

AI coding agents start dev servers, test servers, watchers, background jobs, `sleep` timers, containers and temp dirs, and never clean them up. Over a long day they pile up.

In one real case, leftovers used up local ports until every localhost connection on the machine failed, the agent's own connection included, and only a reboot cleared it. In another, test runs left queue workers, a dashboard on a fixed port and half-hour timers running behind them. Some waiting loops (`until ! pgrep -f X`) match themselves and never end. And the user can't clean up safely, because they don't know what the agent started: killing by name or port also hits the servers they started themselves.

no-zombies records everything the agent starts in a **Ledger**, with proof of identity. When the session ends, the agent's **Zombies** are removed. Anything it didn't start is never removed without asking.

- **Owned** resources are removed at session end. A crashed or killed session is cleaned up at the next session start (the **Sweep**).
- **Suspects** (things that look like leaks but aren't in the Ledger) are listed with their evidence and killed only after your yes.
- **Kept** resources stay running past the session, with a stated reason, and are listed until released.
- The worst patterns are blocked before they run, with a safe rewrite: self-matching waits, `sleep` over 10 minutes, waiting loops with no time bound. Only you can override a block (home config or `NZ_ALLOW`); the agent and a cloned repo can't.
- A one-line report at the end of a turn says what is still running and warns when local sockets run low. It prints nothing when nothing needs attention.

### Install

```
/plugin marketplace add skills-with-teeth/skills-with-teeth
/plugin install no-zombies@skills-with-teeth
```

No other installs: bash (macOS 3.2 is enough) and standard tools. Then run `nz doctor` (`plugins/no-zombies/bin/nz doctor`) to check that the hooks are active and the Ledger dir is private.

### Demo: before and after

The same Leak fixture (a dev server on a port, `sleep 1800` and a background child), next to a Decoy process started outside `nz`:

| | Without no-zombies | With no-zombies |
|---|---|---|
| Dev server after the session | still running | gone |
| `sleep 1800` and background child | still running | gone |
| Your own Decoy process | running | running |

The recording is made by a script that runs the fixture, so it can be rebuilt and can't drift from what the tests prove: [`plugins/no-zombies/tests/demo.sh`](plugins/no-zombies/tests/demo.sh). See [`docs/demo/`](docs/demo/README.md).

### How it compares

Other tools clean up after the fact by guessing: no parent, no TTY, a familiar name or port. no-zombies records what the agent started, so it knows.

| | zclean | cc-reaper | devclean | orphan-reaper | no-zombies |
|---|---|---|---|---|---|
| Cleans up leftovers | yes | yes | yes | yes | yes |
| Finds them by | guessing | guessing | guessing | guessing | a Ledger written at start |
| Blocks bad patterns before they run | no | no | no | no | yes |
| Proves it leaves your own processes alone | no | no | no | no | yes (a Decoy in CI) |
| Containers and temp dirs | varies | varies | varies | varies | yes |

This table reflects our reading of each project's README when we wrote it; those tools change, and some do more than the row says. Check them, and open an issue if we got one wrong. Those tools may be a better fit if you want a cleaner for processes you started by hand, or you need Windows.

### Limits

- On macOS, the session marker can't be read from Apple system binaries such as `sleep` and `bash`. A detached one of those is a Suspect, not Owned, so `nz clean` leaves it alone and asks you ([ADR 0010](docs/adr/0010-macos-marker-only-where-env-is-readable.md)). On Linux every process of your user is readable.
- macOS `mktemp` ignores `TMPDIR`, even with `-t`. Only tools that honour `TMPDIR` (an explicit `"$TMPDIR/..."` template, Python `tempfile`, Node `os.tmpdir`) land in the session temp dir.
- Git worktrees are reported, never deleted.

### Out of scope

- Native Windows (PRs welcome; WSL counts as Linux).
- Deleting git worktrees.
- Cleaning up browser profiles (browser processes are covered as processes).
- Codex and OpenCode adapters (later, on top of the host-neutral `nz` CLI).
- Remote, ssh and Kubernetes resources.
- Stopping runaway agent threads by token or time budget.

## Contributing

Specs are in [`docs/spec/`](docs/spec/no-zombies.md), decisions in [`docs/adr/`](docs/adr/), and words in [`GLOSSARY.md`](GLOSSARY.md). Tests are bats-core and run in CI on macOS and Linux.

## License

[MIT](LICENSE)
