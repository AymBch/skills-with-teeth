# 0010: On macOS the session marker works only where the environment is readable

2026-12-03. Status: accepted.

Detached processes (`nohup … &`, `setsid`, double-forking daemons) are found by the session marker in their environment (ADR 0001). On Linux `/proc/<pid>/environ` is readable for every process of the same user. On macOS the only portable reader is `ps -E`, and it cannot read the environment of Apple-signed system binaries such as `/bin/sleep` and `/bin/bash`; non-Apple binaries (an interpreter such as node or python, a Homebrew tool) are readable. We decided to use the marker wherever the environment is readable and never to guess where it is not: an unreadable process is not added to the Ledger, so it is not Owned and `nz clean` leaves it alone (ADR 0002). We rejected falling back to parent-process or name matching, because that would kill processes we cannot prove we started.

Consequences: on macOS, a detached `sleep` or `bash` escapes `nz clean` and is only a candidate for a Suspect listing. Tests that need a readable marker on macOS use a non-Apple binary; tests with Apple binaries assert the process is not Owned. A test must prove its case through the Ledger, not only through a process being gone.
