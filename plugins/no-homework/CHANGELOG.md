# no-homework

## 0.3.0

### Minor Changes

- [#43](https://github.com/AymBch/skills-with-teeth/pull/43) [`2137f26`](https://github.com/AymBch/skills-with-teeth/commit/2137f26f3b1089649ad7c86b6bf427878af4c296) Thanks [@AymBch](https://github.com/AymBch)! - Blocks more plain Handoffs: a line that starts with "Run", "Execute", "Restart" or "Rerun" and a command ("Run the tests:" with a fenced command, "To verify, run X"), and "run X yourself". Codex and Copilot get the two clearest of these forms. "You can run X" is still never blocked, and is now logged as unsure so `hw report` counts it. The tag also works as `[you - reason]` and `[you: reason]`.

## 0.2.0

### Minor Changes

- [`30f71b1`](https://github.com/AymBch/skills-with-teeth/commit/30f71b1fdf0ed1e4c0c7312fd9f7928fd0705b5e) Thanks [@AymBch](https://github.com/AymBch)! - `hw check` reads your always-mine allowlist (`~/.config/no-homework/always-mine.txt`, or the file named by `HW_ALWAYS_MINE`): a listed step passes as exempt. A copy in the project is ignored, and an allowlist the agent wrote this turn is ignored and logged as suspicious.

- [`8c994ad`](https://github.com/AymBch/skills-with-teeth/commit/8c994ad26ed4916d41cc5d9a1d4d2554a5646b4e) Thanks [@AymBch](https://github.com/AymBch)! - Codex and Copilot CLI get the same check as Claude Code. On Copilot the reply is read from its transcript; both use plain rules. `hw doctor --host claude|codex|copilot` says whether the hooks are installed.

- [`99a8815`](https://github.com/AymBch/skills-with-teeth/commit/99a8815d3ddb4939a826ecba7f558011724dcc8b) Thanks [@AymBch](https://github.com/AymBch)! - A reply to a prompt that asks for instructions ("how do I...") or says the user will do it passes as exempt, read from the Claude Code transcript.

- [`3e8c85f`](https://github.com/AymBch/skills-with-teeth/commit/3e8c85f4b7cff9f0bb056803a50fbfcbf8688205) Thanks [@AymBch](https://github.com/AymBch)! - In a headless Claude Code session (`claude -p`, the Agent SDK, CI) the Stop hook lets a reply that ends in a Handoff through and prints nothing, so a queued job can hand work to a later session. Interactive sessions are blocked as before. New `hw mode` prints the detected mode; `HW_MODE=interactive|headless` overrides it.

- [`c472433`](https://github.com/AymBch/skills-with-teeth/commit/c472433a718a83fe9469457859ac70a1ba950ea7) Thanks [@AymBch](https://github.com/AymBch)! - `hw check` checks each Handoff reason against the shape of its step: a mismatch passes as suspicious, and a no-access tag with no quoted error is blocked.

- [`5ae3e9f`](https://github.com/AymBch/skills-with-teeth/commit/5ae3e9fbba8e7ca6f30da44d1dc3fbd948e8875f) Thanks [@AymBch](https://github.com/AymBch)! - `hw report` shows the Handoff rate per 100 replies over 7 and 30 days, with counts by status and reason. Rows older than 30 days roll into a daily file without changing the rates, and a broken Handoff log never blocks a reply: the error shows in the next report.

- [`487e3e5`](https://github.com/AymBch/skills-with-teeth/commit/487e3e59dca0316b0b52d39b4b3efe5574fdada3) Thanks [@AymBch](https://github.com/AymBch)! - Adds the skill text that teaches an agent the `[you · <reason>]` tag, the four reasons and to try a step first, and a README with install steps for Claude Code, Codex and Copilot CLI.

- [`30cd62d`](https://github.com/AymBch/skills-with-teeth/commit/30cd62d54012c40d38ced641ec38d2fb2c6efae5) Thanks [@AymBch](https://github.com/AymBch)! - Claude Code: a reply that hands a step to you is blocked once with a message that names the line and both fixes, and the retry passes. A turn with a Handoff or a block ends with "Handed to you: N (reasons). Blocked: N."; clean turns stay silent.

- [`8dc0713`](https://github.com/AymBch/skills-with-teeth/commit/8dc071394d53b387f4d8dbbc7affb5f965de6895) Thanks [@AymBch](https://github.com/AymBch)! - `hw check` reads tool use from the transcript: a GUI step is blocked only when a browser or GUI tool was used this session, and a no-access quote that no tool result shows passes as suspicious.

- [`07d7559`](https://github.com/AymBch/skills-with-teeth/commit/07d7559d154da6f58c24f1f8e24d1be537c4c8ee) Thanks [@AymBch](https://github.com/AymBch)! - New Beta plugin: `hw doctor` checks the state directory and warns when another `hw` is first on PATH.

### Patch Changes

- [`6024462`](https://github.com/AymBch/skills-with-teeth/commit/6024462f61d45a89b834c66994fe66d64b94a1b5) Thanks [@AymBch](https://github.com/AymBch)! - `hw check` now blocks a tag with an unknown reason, logs a write to your always-mine allowlist as suspicious (also for `~/.config` and `$HOME` spellings), catches "paste the output" and "let me know what it says" next to a command, applies only the strongest patterns without a transcript, and no longer depends on a temp file to read the reply. `hw doctor --host` checks the host's own installed config.
