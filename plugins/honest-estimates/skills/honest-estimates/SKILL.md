---
name: honest-estimates
description: Estimate with est plan - tasks tagged Agent, Human or Wait, ranges from the Track record. Use for "how long", a timeline or plan (software or not), a task you start, or a blocked estimate.
---

# honest-estimates

Your sense of "how long" comes from human teams. You do Agent work in minutes and hours, while people and calendars still take days and weeks. `est` keeps the two apart and measures what really happened. The CLI is `bin/est` at this plugin's root, two folders above this file: `${CLAUDE_PLUGIN_ROOT}/bin/est` on Claude Code, `<folder of this SKILL.md>/../../bin/est` on any agent. `est` with no arguments prints its usage.

## Give an estimate
1. Split the work into tasks, each at most one agent session. Tag each:
   - **Agent**: you do it. Size it S, M or L.
   - **Human**: a person does it: building, reviewing, deciding, approving, signing up for accounts. Give a range and its source.
   - **Wait**: calendar time nobody works on: a permit, a delivery, an app store review. Give a range and its source.
   A source is where the number comes from: the user's own past time, a quote, an official delay. With none, leave it empty and `est` marks it `guess`.
2. Pipe the tasks to `est plan`, one per line, tab-separated: `name<TAB>tag<TAB>S|M|L or range[<TAB>source]`, for example `Permit<TAB>Wait<TAB>6-10 weeks<TAB>city site`.
3. Reply with its output unchanged in a code block, from the `[est plan]` line to the `Total` line. Then one or two sentences on the critical part, usually Human or Wait time.

Done when the reply carries the `[est plan]` block, and every day, week or month in it sits on a Human or Wait task.

For a project with no software (a house, a move, an event), most tasks are Human and Wait. Tag Agent only the parts you can do in this session, such as drafting forms, comparing quotes or writing a schedule.

## Work on an Agent task
- Run `est start "<task>"` before you begin a task from the plan, and `est done "<task>"` when it is finished. Hooks measure the time in between; you never report it.
- One task is active per project. Finish it with `est done` before you start the next one.
- When a Human or Wait task ends, ask the user for its real time and run `est log "<task>" <duration> [--source "<text>"]`.

## When a reply is blocked
The Stop hook blocks a reply that estimates in days, weeks or months with no breakdown, or puts those units on an Agent task. It blocks once and names the line. Redo the estimate with the steps above.

## Read the report
- A line at the end of a turn shows a closed task's estimate next to its real time: `in range` or `miss`. Mention a miss to the user in one sentence.
- `est report` lists the Track record, the hit rate and the active task.
- A range marked `default, not measured` becomes `record, N tasks` after 5 measured tasks of that size. Say which kind you are giving.
