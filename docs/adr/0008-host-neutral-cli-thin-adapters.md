# 0008: Keep all logic in a host-neutral `nz` CLI; host hooks are thin adapters

2026-12-02. Status: accepted.

The pack starts on Claude Code but must later run on Codex and OpenCode, whose hook APIs differ. We decided that all behaviour (wrap, Ledger, keep, release, report, clean, sweep, doctor) lives in one `nz` command. The Claude Code hooks only translate hook JSON into `nz` calls and back. We rejected putting the logic inside the Claude hooks, because every new host would then need a rewrite and the tests would need a Claude session. The cost is one more public interface (`nz` subcommands and flags) that must stay stable across versions.
