# 0006: Tag containers and temp files by rewriting the agent's commands

2026-12-02. Status: accepted.

Containers and temp dirs have no process group to record. We decided that the PreToolUse hook rewrites the agent's command before it runs. `docker run` and `docker compose up` get a session label, and each session runs with its own `TMPDIR`, so `mktemp` output lands in a dir that is Owned as a whole. That dir is deleted at session end unless a Kept resource still uses it. We rejected diffing `docker ps` and temp dirs before and after each command, for the reasons in 0001. The cost is that the agent's command is no longer exactly what it wrote: a rewrite must be small, visible in the hook output and covered by fixtures. Tools that ignore `TMPDIR` or pass their own temp path still need the Suspect report.
