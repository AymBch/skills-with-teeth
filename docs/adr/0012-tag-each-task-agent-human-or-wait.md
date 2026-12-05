# 0012: Tag each task Agent, Human or Wait instead of a human-work flag

2026-12-04. Status: accepted.

The estimator must also cover work an agent cannot do, such as building a house, where weeks and months are the right answer. The obvious design is a global flag that switches the whole estimate to human mode. We rejected it because real jobs are mixed: an agent drafts the permit forms in minutes, a person builds the walls, and the permit itself is calendar time nobody works on. We decided that every task in a breakdown is tagged Agent, Human or Wait, and that the totals and the Stop hook follow the tags: human time units are allowed on Human and Wait tasks and blocked on Agent tasks or on an estimate with no breakdown. The cost is that the agent must tag every task, and the hook must parse those tags from the reply.
