# 0022: The Handoff detector also blocks a line that orders a command; an offer stays unsure

2026-12-23. Status: accepted. Widens the pattern list of ADR 0017; the rest of that decision stands.

The detector of ADR 0017 keyed on fixed phrases ("now run", "please run", "run this"), so the plainest Handoff of all passed as clean: "Run the tests:" and a fenced command, "To verify, run `pytest -q`.", "Then execute `./deploy.sh` yourself." We decided to block two more forms, both with a concrete command:

- A line that starts with the imperative `run`, `execute`, `restart` or `rerun`. A list number, an opener (now, then, next, first, finally, also) or a lead-in (to verify, to check, to test, to confirm, to fix it) may come before it. The command follows the verb or its object, or sits in the fence below the line. A command in brackets is an aside and does not count.
- `run` (or one of the other three) a command, then `yourself`, in one clause, anywhere in the line.

An imperative at the start of a line has no subject but the reader, so it is a step handed over. The same verb later in a sentence usually has another subject ("the hook will run", "CI runs"), so position is what keeps the pattern precise. Words that make the verb a noun ("run time", "restart policy") are excluded, and so are a result after the command ("Run `npm test` passed"), questions, "if you run it yourself" and "you don't have to run it yourself".

"You can run", "you could run" and "if you want, run" are offers: the work is done and the user may skip the command, so a block would punish a useful pointer. Until now they were logged as clean; with a concrete command they are now logged as `unsure` under the label `you-can-run`, so `hw report` shows how common they are. That count decides whether they are ever promoted. "If you want" also softens the full-rule phrases ("run this", numbered steps); the strongest phrases ("please run", "now run") still block.

With no transcript, a reply cannot be exempted by the user's prompt, so the plain rules take only the two clearest forms: a line that starts with "Run" and ends in a colon with a fence below, and "To verify, run" a command. We rejected taking all forms there, because an answer to "how do I test this?" would be blocked on every such line. The cost is that those two forms can still block a how-to answer once on Codex and Copilot, and that an imperative in the middle of a paragraph or after a bullet still passes.
