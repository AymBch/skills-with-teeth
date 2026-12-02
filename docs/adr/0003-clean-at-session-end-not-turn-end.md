# 0003: Clean at session end and the next session's start, not at turn end

2026-12-02. Status: accepted.

Claude Code's Stop hook fires at the end of every agent turn, and that looks like the natural place to clean up. But an agent often starts a dev server in one turn so the user can try it before the next. Killing at turn end would break that normal flow, and users would turn the skill off. We decided that the SessionEnd hook removes the session's Owned resources (Kept ones excepted). A Sweep at the next SessionStart catches Ledgers from sessions that never reached SessionEnd. The Stop hook only reports what is still running. The cost is that a zombie can live for the length of a session, and a long session with many turns can still pile them up. The Stop report and the prevention rules are what keep that in check.
