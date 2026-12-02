# 0007: The wrapper fails open; prevention rules fail closed

2026-12-02. Status: accepted.

In a security-themed pack it is tempting to block any command the hook can't handle. But the wrapper parses arbitrary shell, and its bugs would then stop the agent from working, which gets the skill uninstalled. We decided that if wrapping fails, the command runs unwrapped, and the failure is logged and shown in the next Stop report. The prevention rules (self-matching waits, long sleeps, waiting loops with no time bound) are the exception. They deny on purpose and stay strict. The cost is that a wrapper bug quietly lowers coverage until someone reads the report. That is why the report has to show it.
