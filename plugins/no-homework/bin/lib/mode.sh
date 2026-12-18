#!/usr/bin/env bash

# no-homework mode: is this session headless (`claude -p`, an Agent SDK run, a
# CI action) or interactive? Prints "headless" or "interactive".
#
# The rule, in order:
#   1. HW_MODE=interactive or HW_MODE=headless wins in both directions.
#   2. Any other non-empty HW_MODE is a detection error: interactive.
#   3. CLAUDE_CODE_ENTRYPOINT in the non-interactive set is headless:
#      sdk-cli (print mode), sdk-ts, sdk-py, claude-code-github-action.
#   4. Anything else, an unset variable or an unknown value, is interactive.
# Failing open to interactive means a detection error keeps the plugin's normal behaviour.
hw_mode() {
  case "${HW_MODE:-}" in
    interactive|headless) printf '%s\n' "$HW_MODE"; return 0 ;;
    "") ;;
    *) printf '%s\n' interactive; return 0 ;;
  esac
  case "${CLAUDE_CODE_ENTRYPOINT:-}" in
    sdk-cli|sdk-ts|sdk-py|claude-code-github-action) printf '%s\n' headless ;;
    *) printf '%s\n' interactive ;;
  esac
}
