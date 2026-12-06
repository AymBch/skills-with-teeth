# honest-estimates

## 0.2.1

### Patch Changes

- [#39](https://github.com/AymBch/skills-with-teeth/pull/39) [`a4dce95`](https://github.com/AymBch/skills-with-teeth/commit/a4dce95d4ae7d95babf5e60a67598e9750aca829) Thanks [@AymBch](https://github.com/AymBch)! - A task started and finished within one reply now records the time it took, instead of 0 min and a miss.

- [#38](https://github.com/AymBch/skills-with-teeth/pull/38) [`826096d`](https://github.com/AymBch/skills-with-teeth/commit/826096dc796c08664e7a85b2f5e46fe1daa070d6) Thanks [@AymBch](https://github.com/AymBch)! - The skill text now tells the agent where `est` is on every agent, not only on Claude Code.

## 0.2.0

### Minor Changes

- [#30](https://github.com/AymBch/skills-with-teeth/pull/30) [`72706c4`](https://github.com/AymBch/skills-with-teeth/commit/72706c4228fb4167275c5682512fd572c7e54018) Thanks [@AymBch](https://github.com/AymBch)! - Works in Codex CLI: the estimate check and Agent time measuring run there too, once you trust the plugin's hooks in `/hooks`. `est doctor` now says which agent's hooks ran last.

- [#33](https://github.com/AymBch/skills-with-teeth/pull/33) [`f59eb42`](https://github.com/AymBch/skills-with-teeth/commit/f59eb42d8923e90447a76b2d703da9ab8053c7b8) Thanks [@AymBch](https://github.com/AymBch)! - Works in Copilot CLI: the estimate check and Agent time measuring run there too. Copilot doesn't show the end-of-turn line, so run `est report` to see results. Hook input that isn't JSON is now reported instead of skipped silently.

## 0.1.1

### Patch Changes

- [#12](https://github.com/AymBch/skills-with-teeth/pull/12) [`0679171`](https://github.com/AymBch/skills-with-teeth/commit/0679171a6aac621d16553db2fde63e835b39499f) Thanks [@AymBch](https://github.com/AymBch)! - Marked as Beta: the plugin works and is tested, but its commands and messages may still change before 1.0. Feedback is welcome in the issues.
