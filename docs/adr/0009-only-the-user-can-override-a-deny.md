# 0009: Only the user can override a prevention deny

2026-12-02. Status: accepted.

A blocked pattern sometimes has a valid use, so there has to be a way to allow it. We decided that only the user can: through `~/.config/no-zombies/config` or the `NZ_ALLOW` env var. A config file inside the project is ignored. We rejected an inline marker such as `# nz:allow <rule>`, which the agent could add itself to get past the rule. We rejected a project-level config, which a cloned repo could ship to switch the rules off. The cost is friction: a user with a real need has to edit a file in their home dir, and the deny message must say exactly what to add.
