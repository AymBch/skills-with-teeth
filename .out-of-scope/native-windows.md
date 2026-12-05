# Native Windows

Running the plugins on Windows without WSL.

## Why this is out of scope

The hooks and CLIs are bash with standard Unix tools (`ps`, `lsof`, `kill`, `awk`), tested in CI on macOS and Linux (ADR 0004). A Windows port would mean a second implementation of process tracking and a third CI platform, kept in step forever. WSL runs the Linux build unchanged, so it counts as Linux.

A pull request that adds Windows support without a second implementation is welcome to start as an issue.

## Requests

None yet.
