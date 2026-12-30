# no-zombies

## 0.3.2

### Patch Changes

- [#46](https://github.com/AymBch/skills-with-teeth/pull/46) [`f5b0640`](https://github.com/AymBch/skills-with-teeth/commit/f5b06402b44942e9d8a7bf2e4c1bf424721f1571) Thanks [@AymBch](https://github.com/AymBch)! - On macOS a wrapped command is much faster: one `ps` call finds its background processes, where there was one call for each running process.

- [#46](https://github.com/AymBch/skills-with-teeth/pull/46) [`76c1271`](https://github.com/AymBch/skills-with-teeth/commit/76c1271f2fb41a258c3029333f0dca4e36bf0d58) Thanks [@AymBch](https://github.com/AymBch)! - `gh run list|view`, `gh pr list|view` and `gh repo view` are no longer wrapped when they stand alone, so a sandbox rule that lets these commands reach GitHub works with no-zombies on.

- [#46](https://github.com/AymBch/skills-with-teeth/pull/46) [`f80ed10`](https://github.com/AymBch/skills-with-teeth/commit/f80ed103648ec012797d879b35457b0d2d2a7591) Thanks [@AymBch](https://github.com/AymBch)! - A plain `git commit` is no longer wrapped, so a message with `<name@host>` in it needs no approval any more.

## 0.3.1

### Patch Changes

- [`6c47213`](https://github.com/AymBch/skills-with-teeth/commit/6c47213d104b2a402952eac90b8f3af731415b10) Thanks [@AymBch](https://github.com/AymBch)! - An empty field in a Ledger line (an empty command, say) no longer shifts the fields after it, so `nz clean`, `nz report` (worktrees included), `nz keep`/`nz release` and the session temp dir read that line correctly. A command holding a raw `\037` character is now escaped in the Ledger too, so it cannot split its line either.

## 0.3.0

### Minor Changes

- [`9065b13`](https://github.com/AymBch/skills-with-teeth/commit/9065b1309d796a6ca524a1840e7ae2df867774f7) Thanks [@AymBch](https://github.com/AymBch)! - In a headless Claude Code session (`claude -p`, the Agent SDK, CI) the Stop hook prints no end-of-turn report. New `nz mode` prints the detected mode; `NZ_MODE=interactive|headless` overrides it.

## 0.2.1

### Patch Changes

- [#38](https://github.com/AymBch/skills-with-teeth/pull/38) [`826096d`](https://github.com/AymBch/skills-with-teeth/commit/826096dc796c08664e7a85b2f5e46fe1daa070d6) Thanks [@AymBch](https://github.com/AymBch)! - `nz report` works from your own terminal and on Codex: with no session it lists what every session still has running, instead of failing with "NZ_SESSION is unset". The skill text now says how to find `nz` on every agent, and what Codex doesn't record.

## 0.2.0

### Minor Changes

- [#35](https://github.com/AymBch/skills-with-teeth/pull/35) [`ddb1a98`](https://github.com/AymBch/skills-with-teeth/commit/ddb1a982a4990900b64b3ba1ba0e312cff662bdd) Thanks [@AymBch](https://github.com/AymBch)! - Works in Codex CLI, once you trust the plugin's hooks in `/hooks`: the worst waiting patterns are blocked there too. Codex can't rewrite a command without skipping your approval prompt, so commands aren't recorded there; what the agent leaves running shows in `nz report` as a Suspect.

- [#34](https://github.com/AymBch/skills-with-teeth/pull/34) [`9f48b7b`](https://github.com/AymBch/skills-with-teeth/commit/9f48b7b4453abf045fc2edbb98c41cab5b849661) Thanks [@AymBch](https://github.com/AymBch)! - Works in Copilot CLI: commands are recorded and the worst waiting patterns are blocked there too, and the agent's leftovers are cleaned at session end. Copilot doesn't show the end-of-turn line, so run `nz report` to see what is still running. `nz doctor` now says which agent's hooks ran last.

## 0.1.1

### Patch Changes

- [#12](https://github.com/AymBch/skills-with-teeth/pull/12) [`0679171`](https://github.com/AymBch/skills-with-teeth/commit/0679171a6aac621d16553db2fde63e835b39499f) Thanks [@AymBch](https://github.com/AymBch)! - Marked as Beta: the plugin works and is tested, but its commands and messages may still change before 1.0. Feedback is welcome in the issues.
