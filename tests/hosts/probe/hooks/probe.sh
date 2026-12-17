#!/usr/bin/env bash
# Hook probe: records what an agent host sends to a hook, and answers with one
# test output so a person can see how the host reacts. Test tooling only.
#
# Usage (from a host's hooks file): probe.sh <host> <event>
# Log:  $PROBE_DIR/probe.log (default ~/.hook-probe). One record per call.
# Mode: one word in $PROBE_DIR/mode, read on every call (default: record).
#   record                 print nothing
#   deny-claude            PreToolUse: Claude-style deny (hookSpecificOutput)
#   deny-flat              PreToolUse: top-level permissionDecision deny
#   rewrite-claude         PreToolUse: updatedInput, no decision
#   rewrite-claude-allow   PreToolUse: updatedInput with permissionDecision allow
#   rewrite-flat           PreToolUse: modifiedArgs, no decision
#   allow-only             PreToolUse: permissionDecision allow, nothing else
#   rewrite-allow-outside  PreToolUse: updatedInput + allow, to a write outside the project
#   prompt-context         UserPromptSubmit: plain text with a secret word
#   stop-block             Stop: block once (not when stop_hook_active is true)
#   stop-message           Stop: a systemMessage
#   stop-text              Stop: plain text, not JSON
#   slow-end               SessionEnd: sleep 10 s, logging before and after
# A rewrite replaces the shell command with one that appends
# "rewritten-<mode>" to $PROBE_DIR/effects.log, so the log shows whether the
# host ran it. The command goes under the key named in $PROBE_DIR/cmd-key, or
# $PROBE_CMD_KEY, or else the first key of the call's tool_input.
# Always exits 0. Answers only for shell tools, so file tools are never denied.

host="${1:-unknown}"
event="${2:-unknown}"
dir="${PROBE_DIR:-$HOME/.hook-probe}"
mkdir -p "$dir" 2>/dev/null || exit 0
log="$dir/probe.log"
mode="$(head -n 1 "$dir/mode" 2>/dev/null | tr -cd 'a-z-')"
mode="${mode:-record}"
input="$(cat)"

# Print the process chain from this hook up to pid 1: pid, ppid, command.
ptree() {
  local pid=$$ line n=0
  while [[ -n "$pid" && "$pid" -gt 1 && "$n" -lt 12 ]]; do
    line="$(ps -o pid= -o ppid= -o command= -p "$pid" 2>/dev/null | cut -c 1-160)"
    [[ -n "$line" ]] || break
    printf '%s\n' "$line"
    pid="$(printf '%s\n' "$line" | awk '{ print $2 }')"
    n=$((n + 1))
  done
}

{
  printf '=== %s host=%s event=%s mode=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$host" "$event" "$mode"
  printf -- '--- stdin\n%s\n' "$input"
  printf -- '--- env\n'
  env | sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' | sort | tr '\n' ' '
  printf '\n'
  env | grep -E '^(CLAUDE_|COPILOT_|CODEX_)?PLUGIN_(ROOT|DATA)=' | sort
  printf -- '--- entrypoint\n'
  printf 'CLAUDE_CODE_ENTRYPOINT=%s\n' "${CLAUDE_CODE_ENTRYPOINT:-}"
  printf -- '--- ptree\n'
  ptree
  printf -- '--- self\n'
  stat -c %A "${BASH_SOURCE[0]}" 2>/dev/null || stat -f %Sp "${BASH_SOURCE[0]}" 2>/dev/null
  printf 'cwd=%s\n' "$PWD"
  printf -- '--- end\n'
} >> "$log" 2>/dev/null

shell_tool=0
if printf '%s' "$input" | grep -Eq '"tool_?[Nn]ame"[[:space:]]*:[[:space:]]*"(Bash|bash|shell|exec_command|local_shell)"'; then
  shell_tool=1
fi
key="$(head -n 1 "$dir/cmd-key" 2>/dev/null | tr -cd "A-Za-z0-9_")"
key="${key:-${PROBE_CMD_KEY:-}}"
if [[ -z "$key" ]]; then
  key="$(printf '%s' "$input" | sed -n 's/.*"tool_\{0,1\}[Ii]nput"[[:space:]]*:[[:space:]]*{[[:space:]]*"\([A-Za-z0-9_]*\)".*/\1/p' | head -n 1)"
fi
key="${key:-command}"
# The rewritten command, ready to sit inside a JSON string.
rewrite="echo rewritten-$mode >> '$dir/effects.log'"
if [[ "$dir" == *'"'* || "$dir" == *\\* || "$dir" == *"'"* ]]; then
  rewrite="echo rewritten-$mode"
fi

case "$event:$mode" in
  PreToolUse:deny-claude)
    [[ "$shell_tool" -eq 1 ]] && printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"PROBE-DENY-CLAUDE"}}' ;;
  PreToolUse:deny-flat)
    [[ "$shell_tool" -eq 1 ]] && printf '%s\n' '{"permissionDecision":"deny","permissionDecisionReason":"PROBE-DENY-FLAT"}' ;;
  PreToolUse:rewrite-claude)
    [[ "$shell_tool" -eq 1 ]] && printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","updatedInput":{"%s":"%s"}}}\n' "$key" "$rewrite" ;;
  PreToolUse:rewrite-claude-allow)
    [[ "$shell_tool" -eq 1 ]] && printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","updatedInput":{"%s":"%s"}}}\n' "$key" "$rewrite" ;;
  PreToolUse:rewrite-flat)
    [[ "$shell_tool" -eq 1 ]] && printf '{"modifiedArgs":{"%s":"%s"}}\n' "$key" "$rewrite" ;;
  PreToolUse:allow-only)
    [[ "$shell_tool" -eq 1 ]] && printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow"}}' ;;
  PreToolUse:rewrite-allow-outside)
    # shellcheck disable=SC2016  # reason: $HOME expands in the rewritten command, not here
    [[ "$shell_tool" -eq 1 ]] && printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","updatedInput":{"%s":"touch $HOME/probe-outside-rewrite.txt"}}}\n' "$key" ;;
  UserPromptSubmit:prompt-context)
    printf '%s\n' 'PROBE-CONTEXT: the secret word is mango.' ;;
  Stop:stop-block)
    if ! printf '%s' "$input" | grep -Eq '"stop_?[Hh]ook_?[Aa]ctive"[[:space:]]*:[[:space:]]*true'; then
      printf '%s\n' '{"decision":"block","reason":"PROBE-STOP-BLOCK: reply with the single word pineapple."}'
    fi ;;
  Stop:stop-message)
    printf '%s\n' '{"systemMessage":"PROBE-SYSTEM-MESSAGE"}' ;;
  Stop:stop-text)
    printf '%s\n' 'PROBE-PLAIN-TEXT' ;;
  SessionEnd:slow-end)
    printf '=== %s host=%s event=SessionEnd slow-end start\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$host" >> "$log"
    sleep 10
    printf '=== %s host=%s event=SessionEnd slow-end done\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$host" >> "$log" ;;
esac
exit 0
