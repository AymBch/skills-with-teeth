# honest-estimates

> **Beta.** It works and is tested on macOS and Linux, but commands and messages may change before 1.0. Feedback is welcome in the [issues](https://github.com/AymBch/skills-with-teeth/issues).

Ask a coding agent how long an app will take and it answers like a human team: "2–3 weeks". It often does the work in hours. honest-estimates makes every estimate a breakdown of tasks, each tagged Agent, Human or Wait, with ranges that come from what your past tasks really took.

## What it does

The agent's sense of time comes from people. For work it does itself, that is far too slow. For work it can't do, such as building a house, weeks are the honest answer. A prompt that says "remember you are fast" gets both cases wrong and is never checked.

honest-estimates splits an estimate into tasks, each tagged:

- **Agent**: the agent does it. Sized S, M or L, and measured by hooks, so the agent never grades itself.
- **Human**: a person does it: building, reviewing, deciding, approving.
- **Wait**: calendar time nobody works on: a permit, a delivery, an app store review.

Every task is a range with a named source, and the totals show **Agent time**, **Human time** and **Wait time** apart. The ranges come from your **Track record**: past estimates next to the real time each task took. Until a size has 5 measured tasks, a shipped default is used and marked `default, not measured`.

An app:

```
[est plan] project: notes-app
Agent  45 min to 2 h      Sync engine  (default, not measured)
Agent  10 min to 40 min   Settings screen  (record, 12 tasks)
Human  30 min to 1 h      Review the build  (guess)
Wait   1 d to 3 d         App store review  (store review times)
Total  Agent 55 min to 2 h 40 m, Human 30 min to 1 h, Wait 1 d to 3 d
```

A house, where the agent drafts and compares while people build:

```
[est plan] project: house
Agent  15 min to 45 min   Draft the permit application  (default, not measured)
Wait   6 w to 10 w        Building permit  (city site)
Human  3 w to 5 w         Foundation and frame  (contractor quote)
Total  Agent 15 min to 45 min, Human 3 w to 5 w, Wait 6 w to 10 w
```

## When it acts

| Moment                   | What happens                                                                                                                                                                                                                            |
| ------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| You send a message       | Hooks note that the agent is working, so time spent waiting for you is not counted.                                                                                                                                                     |
| The agent ends its reply | The reply is checked. One that estimates in days, weeks or months with no breakdown, or puts those units on an Agent task, is blocked once, naming the line. If `est` itself fails, the reply goes through and the failure is reported. |
| A task closes            | A line at the end of the turn shows the estimate next to the real time: `in range` or `miss`.                                                                                                                                           |
| Session end              | Timing for the session is closed. Parallel sessions count once.                                                                                                                                                                         |

The agent wraps an Agent task in `est start` and `est done`, and records a Human or Wait task's real time with `est log <task> <duration>`. `est report` shows the Track record and its hit rate.

Headless mode (Claude Code only: `claude -p`, the Agent SDK, CI): no reply is blocked, timing is still measured, and each Track record row is tagged with its mode. `EST_MODE=interactive|headless` overrides the detection.

## Install

In Claude Code:

```
/plugin marketplace add AymBch/skills-with-teeth
/plugin install honest-estimates@skills-with-teeth
```

In Codex CLI:

```
codex plugin marketplace add AymBch/skills-with-teeth
codex plugin add honest-estimates@skills-with-teeth
```

Then start `codex` and trust the plugin's hooks when it asks (or in `/hooks`). Codex runs no plugin hook until you do, and asks again after every update of the plugin.

In Copilot CLI:

```
copilot plugin marketplace add AymBch/skills-with-teeth
copilot plugin install honest-estimates@skills-with-teeth
```

Nothing else to install: bash (the 3.2 that macOS ships is enough) and standard tools. Then ask your agent to "run est doctor" (from a clone of this repo: `plugins/honest-estimates/bin/est doctor`). It says which agent's hooks ran last; "none seen yet" after a message means they are not running.

The Track record is one file per user at `~/.local/state/honest-estimates/record.tsv` (or under `$XDG_STATE_HOME`), shared across your projects.

## It's working if

- Ask "how long will this take?" and the reply has an `[est plan]` block with Agent, Human and Wait tasks, not a bare "2–3 weeks".
- No day, week or month appears on an Agent task.
- After a task closes, the end of the turn shows its estimate next to the real time.
- `est report` shows your hit rate, and after 5 measured tasks of a size, its ranges say `record, N tasks` instead of `default, not measured`.

## Limits

- Agent time is measured only between `est start` and `est done`. A task the agent never starts is not measured.
- One Agent task is active per project at a time.
- Human and Wait times are what you log with `est log`; nothing measures them.
- Until a size has 5 measured tasks, its range is a shipped default, not your own record. The plan says which one it used.
- On Codex, a session's end is noted 1 to 2 minutes after you close it. Agent time already stops at the end of each reply, so this matters only for a reply cut off by closing Codex.
- On Copilot CLI, the end-of-turn line is not shown: Copilot drops it. Run `est report` to see a closed task's estimate next to its real time.
- On Copilot CLI, the reply is read from Copilot's own session log, whose format is not documented. If a Copilot update changes it, the check stops (replies go through) until this plugin catches up; timing keeps working.

## Out of scope

- Scheduling: dependencies, critical path, Wait time overlapping work.
- Measuring Human time automatically.
- Sharing a Track record with a team, and money estimates.
- Native Windows.

## Changelog

Each release is listed in `CHANGELOG.md` in this folder, from the first release on. The design is in [`docs/spec/honest-estimates.md`](../../docs/spec/honest-estimates.md).
