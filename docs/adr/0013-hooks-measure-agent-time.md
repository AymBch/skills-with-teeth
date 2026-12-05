# 0013: Hooks measure Agent time; the agent never reports its own

2026-12-05. Status: accepted.

The Track record is only worth something if the real times in it are true. The simple design lets the agent call `est done <task> <duration>` when it finishes. We rejected it because the agent would be grading its own estimate, which is exactly the prompt-only trust this pack exists to remove. We decided that the agent only names the active task (`est start <task>`), and the host hooks write the timestamps against it: each user prompt starts work, each Stop and the session end stop it. The CLI computes Agent time from those intervals only, so time spent waiting for the user is not counted. Human and Wait times are still logged by the user, since no hook can see them. The cost is that time is wrong when the agent forgets to switch tasks, so the Stop report must show which task the time went to.
