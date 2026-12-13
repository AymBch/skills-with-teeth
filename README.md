# skills-with-teeth

**Agent skills your agent can't ignore, because hooks enforce them.**

Most agent skills are prompt text. The agent reads "clean up what you start" or "estimate honestly", and on a busy run it forgets. A rule in a prompt is a suggestion.

Each skill here ships with **hooks and a small CLI** that enforce its rules. They block a bad command before it runs, clean up at session end, and check a reply before you see it. Every rule is tested in CI on macOS and Linux, including a test that proves the skill leaves your own processes alone.

## Skills

| Skill                                                      | What it stops                                                                                                                                                                                 | Status | Version                                                                                                                                     | Agents                          |
| ---------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------- |
| [**no-zombies**](plugins/no-zombies/README.md)             | Dev servers, watchers, timers, containers and temp dirs the agent starts and never stops. It records them and removes them at session end, and never touches yours without asking.            | Beta   | ![version](https://img.shields.io/github/package-json/v/AymBch/skills-with-teeth?filename=plugins%2Fno-zombies%2Fpackage.json&label=)       | Claude Code, Codex, Copilot CLI |
| [**honest-estimates**](plugins/honest-estimates/README.md) | "2–3 weeks" for work the agent does in hours. Estimates become Agent, Human and Wait tasks, with ranges measured from your real past tasks.                                                   | Beta   | ![version](https://img.shields.io/github/package-json/v/AymBch/skills-with-teeth?filename=plugins%2Fhonest-estimates%2Fpackage.json&label=) | Claude Code, Codex, Copilot CLI |
| [**no-homework**](plugins/no-homework/README.md)           | Replies that hand you a step the agent could do itself ("now run this and tell me"). It blocks the reply once, accepts a tagged step with a real reason, and counts Handoffs per 100 replies. | Beta   | ![version](https://img.shields.io/github/package-json/v/AymBch/skills-with-teeth?filename=plugins%2Fno-homework%2Fpackage.json&label=)      | Claude Code, Codex, Copilot CLI |

**Beta** means it works and is tested, but commands and messages may change before 1.0.

### What is enforced on each agent ([what we observed](docs/hosts/))

| Rule                                                                             | Claude Code | Codex                                                                                                                              | Copilot CLI                                                               |
| -------------------------------------------------------------------------------- | ----------- | ---------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| no-zombies: block self-matching waits, `sleep` over 10 min, unbounded wait loops | yes         | yes                                                                                                                                | yes                                                                       |
| no-zombies: record what the agent starts and remove it at session end            | yes         | partly: Codex can't rewrite a command without skipping your approval prompt, so leftovers are listed as Suspects for you to decide | yes                                                                       |
| honest-estimates: block a bare "2–3 weeks" with no breakdown                     | yes         | yes                                                                                                                                | yes, read from Copilot's session log                                      |
| honest-estimates: measure Agent time                                             | yes         | yes                                                                                                                                | yes                                                                       |
| no-homework: block a reply that hands you a command, once, and log it            | yes         | yes: plain rules, no transcript read                                                                                               | yes, read from Copilot's session log; plain rules                         |
| All three: end-of-turn report line                                               | yes         | yes                                                                                                                                | no: Copilot doesn't show it; run `nz report`, `est report` or `hw report` |

## Install

Add the marketplace once, then install the skills you want. In Claude Code:

```
/plugin marketplace add AymBch/skills-with-teeth
/plugin install no-zombies@skills-with-teeth
/plugin install honest-estimates@skills-with-teeth
/plugin install no-homework@skills-with-teeth
```

In Codex CLI; then start `codex` and trust the hooks when it asks (or in `/hooks`), and again after each update:

```
codex plugin marketplace add AymBch/skills-with-teeth
codex plugin add no-zombies@skills-with-teeth
codex plugin add honest-estimates@skills-with-teeth
codex plugin add no-homework@skills-with-teeth
```

In Copilot CLI:

```
copilot plugin marketplace add AymBch/skills-with-teeth
copilot plugin install no-zombies@skills-with-teeth
copilot plugin install honest-estimates@skills-with-teeth
copilot plugin install no-homework@skills-with-teeth
```

No other installs: bash (the 3.2 that macOS ships is enough) and standard tools. Updates arrive when a plugin's version changes, and each release is listed in that plugin's `CHANGELOG.md`.

## Contributing

Found a bug or have an idea? Read [`SCOPE.md`](SCOPE.md) and [`CONTRIBUTING.md`](CONTRIBUTING.md), then [open an issue](https://github.com/AymBch/skills-with-teeth/issues/new/choose). Specs are in [`docs/spec/`](docs/spec/), decisions in [`docs/adr/`](docs/adr/), and words in [`GLOSSARY.md`](GLOSSARY.md). Tests are bats-core and run in CI on macOS and Linux.

## License

[MIT](LICENSE)
