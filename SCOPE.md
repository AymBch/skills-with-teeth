# Scope

skills-with-teeth is a small set of skills for AI coding agents about reliability and security, where hooks and a CLI enforce the rules instead of prompt text alone. Ideas are welcome; each one is judged against the bar below.

## The bar

An issue stays open when it clears both parts:

1. **Observed failure.** It describes something that went wrong in a real session: what you ran, what the skill did, what you expected. "It would be better if…" does not clear this part.
2. **Fits the purpose.** The fix is a rule a hook or the CLI can enforce, about reliability or security. It does not match anything in [`.out-of-scope/`](.out-of-scope/), and it is not a setting for one person's workflow (that belongs in your own config).

A one-word fix and a rewrite face the same bar. Reactions and +1 comments don't count towards it.

## By kind

- **Bug in a skill**: the bar above.
- **New skill idea**: welcome as an issue when it names an agent failure you have seen and a rule that would stop it. We build few skills, because each one is permanent maintenance.
- **Another agent (Claude Code, Codex and Copilot CLI are supported)**: welcome as an issue when the agent has hooks that can block a shell command and see the end of a turn. Each host means an adapter per skill to maintain, so say which agent and how many people use it.
- **Native Windows**: out of scope for now; see [`native-windows.md`](.out-of-scope/native-windows.md).

## Already decided

Each file in [`.out-of-scope/`](.out-of-scope/) records one rejected idea and why. Read them before filing.

## Unclear issues

An issue that can't be judged against the bar gets one round of questions and the `needs-info` label. With no reply in 14 days, it is closed. Rejections close as "not planned" with the `wontfix` label.
