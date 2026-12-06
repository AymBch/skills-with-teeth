---
id: honest-estimates
status: settled
---
# honest-estimates

## Problem
Ask an AI coding agent how long a project will take and it answers like a human team: "2–3 weeks", "a few months". That is what its training data says. But the agent often does the same work in hours or days, so the estimate is wrong by an order of magnitude, and the user plans around a number nobody measured. The opposite mistake happens too: for work the agent can't do (building a house, waiting for a permit), "agents are fast" is false, and weeks are the honest answer. Prompt text that says "remember you are fast" doesn't fix either case: the agent forgets it, and nothing ever checks the estimate against what really happened.

## Solution
Install the honest-estimates plugin. From then on an estimate is a breakdown of tasks, each tagged **Agent**, **Human** or **Wait**, each a range with a named source, and totals for Agent time, Human time and Wait time. The numbers come from the user's Track record, which lists past estimates next to the real time each task took. Hooks measure Agent time, so the agent never grades itself. When a task is done, the end-of-turn report shows the estimate next to the real time and flags a miss. A reply that gives an estimate in human time units for agent work, or with no breakdown at all, is blocked once with a pointer to `est plan`. The same skill works for any project an agent helps plan, software or not.

## User stories
1. As a developer, I want an agent's estimate of software work to reflect how fast the agent really works, so that I don't plan weeks for a job that takes an afternoon.
2. As a developer, I want Agent time, Human time and Wait time shown separately, so that I see that my reviews and decisions are often the real bottleneck.
3. As someone planning a non-software job (a house, a move, an event), I want Human and Wait tasks estimated in normal calendar units, so that the skill doesn't make human work look agent-fast.
4. As someone planning a mixed job, I want the parts the agent can do (drafting permit forms, comparing quotes) tagged Agent, so that I see where the agent saves time.
5. As a developer, I want every task and every total as a range, so that the uncertainty is visible.
6. As a developer, I want every number to name its source (Track record, default, logged time, quote, official delay), so that I can tell measured numbers from guesses.
7. As a developer, I want Agent time measured by hooks, so that the agent can't report a flattering number.
8. As a developer, I want to log the real time of Human and Wait tasks with one command, so that later estimates of human work improve too.
9. As a developer, I want the end-of-turn report to show estimate against real time when a task is done, and flag a miss outside the range, so that I see whether estimates are getting better.
10. As a developer, I want an estimate in "weeks" for agent work, or with no breakdown, blocked once with a pointer to `est plan`, so that the habit is caught without stopping the agent for good.
11. As a developer, I want "3 weeks" allowed on a Human or Wait task, so that the hook never blocks a correct estimate.
12. As a developer, I want useful default ranges on a fresh install, marked "default, not measured", so that the skill helps on day one and is honest about it.
13. As a developer, I want one Track record across all my projects, so that speed learned in one repo helps the next.
14. As a developer, I want parallel agents on one task counted once by wall-clock time, with the session count beside it, so that parallel work doesn't look slower than it was.
15. As a developer, I want `est report` to show my Track record and how often estimates hit their range, so that I can trust (or distrust) the numbers.
16. As a developer, I want `est doctor` to check the install, so that I know the hooks are on.
17. As a developer on macOS or Linux (WSL included), I want it to work with no extra installs, so that setup is one plugin install.
18. As a future host maintainer (Codex, OpenCode), I want all logic in a host-neutral CLI, so that adding a host means writing one thin adapter.

## Implementation decisions
- **Plugin**: `plugins/honest-estimates/`, listed in the root marketplace file (ADR 0005). README line: "built for coding agents, works for any project an agent helps plan".
- **`est` CLI** (ADR 0008): all logic lives here. Subcommands:
  - `plan`: reads a task list (one task per line, tab-separated: name, tag, then a size S/M/L for Agent tasks or a range plus a source for Human and Wait tasks) and prints the breakdown with ranges, sources and per-tag totals. Each estimated task is saved as open in the Track record.
  - `start <task>`: marks the active task for this session.
  - `done <task>`: closes it; its measured Agent time goes into the Track record.
  - `log <task> <duration> [--source <text>]`: real time of a Human or Wait task.
  - `check`: reads a reply on stdin and exits non-zero with a message when it breaks the estimate rule (below).
  - `tick <event> --session <id> [--host <host>]`: called by hooks only, writes a timestamp for the active task and notes which host's hooks ran.
  - `report`, `doctor` (also says which host's hooks ran last, and what that host needs: trusting the hooks on Codex, `est report` on Copilot CLI).
  This is a public interface and stays stable.
- **Tags** (ADR 0012): every task is Agent, Human or Wait. There is no global human-mode flag. Totals are given per tag; v1 does no scheduling, so Wait tasks are not overlapped with others.
- **Task size**: an Agent task is at most about one agent session. `plan` refuses an Agent task with no size.
- **Ranges and sources**: every task and total is a low–high range. Sources are `record` (enough Track record entries), `default`, `logged`, or free text for a quote or official delay. A Human or Wait range with no source is printed as `guess`.
- **Where Agent numbers come from** (ADR 0011): with at least 5 measured Agent tasks of a size, the range is the middle 80% of the last 20 of that size. Below that, shipped defaults are used and marked `default, not measured`: S 15–45 min, M 45 min–2 h, L 2–5 h.
- **Measuring Agent time** (ADR 0013): the UserPromptSubmit hook runs `est tick work`, the Stop hook `est tick idle`, the SessionEnd hook `est tick end`. Agent time is the sum of work-to-idle intervals for the active task, so time spent waiting for the user is not counted. Intervals from parallel sessions on the same task are merged (union), and the session count is kept. A task started and done within one reply has no tick in between, so `done` counts from `start` to now, as one session.
- **Track record** (ADR 0014): one tab-separated file per user at `$XDG_STATE_HOME/honest-estimates/record.tsv` (default `~/.local/state/…`), dir 0700. Fields: date, project, task, tag, size, low, high, actual, source, sessions, state (open, done). Timestamps go in a per-session file next to it. Bash 3.2 and `awk` only (ADR 0004).
- **The estimate rule** (`est check`, run by the Stop hook on the last reply): a reply breaks the rule when it has an effort phrase (take, need, build, finish, estimate, about) with a duration in days, weeks or months, and either no `est plan` breakdown in the reply or that duration sits on an Agent task. Human and Wait tasks may use any unit.
- **Block once, fail open** (in line with ADR 0007): the Stop hook blocks a breaking reply once, with a message pointing to `est plan`. If the host says the agent is already continuing from a block, it lets the reply through. Any `est` error lets the reply through and is shown in the next report.
- **Stop report**: one line only when a task was closed this turn ("estimated 2–4 h, took 3 h 10 m, in range" or "miss: took 6 h"), or when a check failed open. Otherwise silent.
- **Skill text**: tells the agent to break work into tagged tasks, run `est plan` before giving any estimate, run `est start`/`est done` around a task, and ask the user to `est log` Human and Wait tasks when they finish.
- **Hosts** (ADR 0016): Claude Code (`hooks/hooks.json`) and Codex CLI (`hooks/codex.json`) run the same adapters; the host name is the adapter's first argument. On Codex everything above holds as on Claude Code (`docs/hosts/codex.md`), with two differences: hooks run only after the user trusts them in `/hooks`, again after every plugin update, and SessionEnd comes 1–2 minutes after the window closes with 3 s to run. The Stop tick already closes every finished reply, so only a reply cut off by closing Codex is affected.
  Copilot CLI (`hooks/copilot.json`) runs them too (`docs/hosts/copilot.md`), with three differences. Its Stop input has no reply text, so the Stop adapter checks the transcript's last `assistant.message` when its phase is `final_answer`; any other shape lets the reply through. It does not show `systemMessage`, so the Stop report is only in `est report`. SessionEnd gets about 2 s before Copilot exits. Input that is not JSON is let through on every host and logged with `est fail`.
- **Platforms**: macOS and Linux, WSL counted as Linux. Native Windows is out.

## Testing decisions
- **Seam**: the `est` CLI, plus each hook adapter tested as JSON in and JSON out. A fake clock (`EST_NOW`) makes timing tests exact; tests point `XDG_STATE_HOME` at a temp dir and never touch the user's real Track record.
- **Cases** (bats-core, CI on macOS and Linux): `plan` prints per-tag totals and marks defaults and guesses; defaults give way to the Track record after 5 entries; `tick` sequences give the right Agent time and skip idle gaps; two parallel sessions on one task are merged, not added; start and done in one reply count the time between them; `done` writes the record and the report shows in range or miss; `check` blocks "this will take 2–3 weeks" with no breakdown, blocks weeks on an Agent task, allows weeks on a Human or Wait task, allows a reply with no estimate; the Stop adapter blocks once and passes on the second try; a broken record file fails open and is reported.
- **Prior art**: `plugins/no-zombies/tests/` for the hook JSON tests and the bats layout.

## Out of scope
- Scheduling: dependencies, critical path, overlapping Wait time with work.
- Measuring Human time automatically.
- Sharing a Track record with a team.
- Money estimates.
- Native Windows, and an OpenCode adapter (later, on top of `est`).

## Open questions
None.
