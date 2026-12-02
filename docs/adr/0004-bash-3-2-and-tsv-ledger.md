# 0004: Write hooks and scripts in bash 3.2 with a plain-text Ledger

2026-12-02. Status: accepted.

The hooks run on every shell command, on any Mac or Linux machine, and must work right after install. We decided to write them in bash compatible with the 3.2 that macOS ships, using only standard tools (`ps`, `lsof`, `kill`, `docker` when present). The Ledger is tab-separated text, so no `jq` is needed. We rejected Python because a fresh macOS has no working python3 until the developer tools are installed. We rejected Node because Claude Code's native installer no longer brings Node with it. The cost is that bash 3.2 has no associative arrays, `mapfile` or `${var,,}`, and `ps`/`lsof` output differs between BSD and GNU. Every script needs CI on both macOS and Linux to stay honest.
