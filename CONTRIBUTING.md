# Contributing

Every issue is judged against the bar in [`SCOPE.md`](SCOPE.md). Read it first.

## Where each request goes

| You have | Go to |
|---|---|
| A bug in a skill | [Bug issue](https://github.com/AymBch/skills-with-teeth/issues/new?template=bug.yml) |
| A change to an existing skill | [Idea issue](https://github.com/AymBch/skills-with-teeth/issues/new?template=idea.yml) |
| An idea for a new skill | [Idea issue](https://github.com/AymBch/skills-with-teeth/issues/new?template=idea.yml), after reading [`.out-of-scope/`](.out-of-scope/) |
| A question, or "how do I…?" | An issue with the `question` label |
| A pull request | Welcome for a bug or an issue marked `ready-for-agent` or `ready-for-human`. Open the issue first for anything else. |

## Issues written with AI

Agents are welcome to help, but you post the issue, so you own it:

- **One problem per issue.** Several findings from one session are several issues.
- **Short.** If it does not fit on one screen, cut it.
- **Repro first.** The steps that show the problem come before any analysis.
- **No pasted rewrites.** Describe the problem; don't paste a rewritten skill or a full plan.
- **Not your project's issues.** If your agent files tickets for your own project here, it has the wrong repo.

## Pull requests

- Read [`AGENTS.md`](AGENTS.md): bash 3.2, standard tools only, `shellcheck` clean, a bats test that failed before the change.
- A PR that changes `plugins/<skill>/` adds a change note (`npx changeset`); CI checks for it.
- Fill in the PR template: Summary, Evidence (before and after), Merge danger.
- Specs are in [`docs/spec/`](docs/spec/), decisions in [`docs/adr/`](docs/adr/), words in [`GLOSSARY.md`](GLOSSARY.md), and how issues are worked in [`docs/agents/issue-tracker.md`](docs/agents/issue-tracker.md).
