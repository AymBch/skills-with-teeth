---
name: no-zombies
description: Work safely with the no-zombies Ledger - when to keep a server past the session, how to read `nz report`, how to use the rewrite a deny gives, and never to kill a Suspect without the user's yes. Use when you start servers, watchers, containers or timers, or when a command is denied or a report line appears.
---

# no-zombies

Hooks record everything you start in a Ledger and remove your Zombies when the session ends. This text tells you how to work with that. The CLI is `bin/nz` at this plugin's root, two folders above this file: `${CLAUDE_PLUGIN_ROOT}/bin/nz` on Claude Code, `<folder of this SKILL.md>/../../bin/nz` on any agent.

## Keep a server only with a reason
- Default: do nothing. A dev server you start stays up between turns and is removed at session end.
- Run `nz keep <id> "<reason>"` only when the user wants the resource to outlive the session (for example "leave the dev server up while I test"). The id is the pid shown by `nz report`.
- Always state the reason in the user's terms. Never keep something to avoid a cleanup you find inconvenient.
- A Kept resource is listed in every report until `nz release <id>`. Release it when the work is done.

## Read the report
`nz report` shows what is still running:
- **Owned**: you started it. It is removed at session end. Stop it yourself once you no longer need it.
- **Kept**: left running on purpose, with its reason.
- **Suspect**: looks like a Zombie but is not in the Ledger.
- Also: wrap failures (a command ran unrecorded) and a socket warning (TIME_WAIT or ESTABLISHED counts near the limit, with the top holders). Treat a socket warning as a cause to find before localhost breaks.
- No report line at the end of a turn means nothing needs attention.

## When a command is denied
A deny names the rule and gives a `Fix:` line. Run the rewrite it gives; do not retry the same command.
- `self-match-wait`: a `pgrep -f` or `pkill -f` pattern that matches your own shell. Bracket the pattern (`'[f]oo'`) or wait on a pid from the Ledger.
- `long-sleep`: `sleep` over 10 minutes. Use a bounded loop or `timeout 600 <cmd>`.
- Waiting loops with no bound: add `timeout` or a count.
- Never add `NZ_ALLOW=...`, edit `~/.config/no-zombies/config` or look for another way past a deny. Only the user can allow a rule (ADR 0009). If the rewrite truly cannot work, tell the user which rule blocked you and why.

## Suspects need a yes
- Never kill a Suspect, and never kill by name or port (`pkill node`, `kill $(lsof -ti :3000)`). It may be the user's own server.
- Show the user the Suspect with its evidence from `nz report`, and ask.
- Only after an explicit yes, run `nz kill-suspect <id> --yes`.
- Git worktrees are reported only. Never delete one because a report lists it.

## Platform notes
- On Codex, hooks check commands but don't record them: a rewrite would skip the user's approval prompt. What you leave running shows as a Suspect, and only the user's yes removes it, so stop your own servers before you finish.
- On macOS the session marker cannot be read from Apple system binaries such as `sleep` and `bash`, so a detached one is a Suspect, not Owned (ADR 0010). Start long-lived work through `nz run -- <cmd>` or a non-Apple binary.
- macOS `mktemp` ignores `TMPDIR`. Use `"$TMPDIR/name.XXXXXX"` so files land in the session temp dir.
