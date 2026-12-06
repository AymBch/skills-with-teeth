#!/usr/bin/env bash

# Prevention rules for `nz check -- <cmd>`. Sourced by bin/nz.
# Each rule inspects the command text and sets NZ_RULE_REASON and
# NZ_RULE_FIX when it denies. Stable rule names: self-match-wait, long-sleep,
# unbounded-wait.

NZ_RULE_REASON=""
NZ_RULE_FIX=""

# Split a command into one word per line, with shell separators as own words.
nz_rules_words() {
  printf '%s\n' "$1" | tr '\n' ';' | sed -e 's/&&/ ; /g' -e 's/||/ ; /g' -e 's/[;|&()]/ ; /g' |
    tr -s ' \t' '\n'
}

# Strip one pair of surrounding quotes from a word.
nz_rules_unquote() {
  local w="$1"
  case "$w" in
    \'*\') w="${w#?}"; w="${w%?}" ;;
    \"*\") w="${w#?}"; w="${w%?}" ;;
  esac
  printf '%s\n' "$w"
}

# self-match-wait: pgrep -f / pkill -f with a plain literal pattern matches the
# calling shell's own command line. A bracket expression cannot self-match.
nz_rule_self_match_wait() {
  local cmd="$1" word state="" hasf=0 skip=0 pat
  while IFS= read -r word; do
    if [[ -z "$state" ]]; then
      case "${word##*/}" in
        pgrep|pkill) state=opts; hasf=0; skip=0 ;;
      esac
      continue
    fi
    if [[ "$word" == ";" ]]; then state=""; continue; fi
    if (( skip )); then skip=0; continue; fi
    case "$word" in
      --*) ;;
      -*[uUgPstG]) skip=1; [[ "$word" == *f* ]] && hasf=1 ;;
      -*) [[ "$word" == *f* ]] && hasf=1 ;;
      *)
        pat="$(nz_rules_unquote "$word")"
        state=""
        if (( hasf )) && [[ -n "$pat" && "$pat" != *'['* && "$pat" != *'$'* && "$pat" != *'`'* ]]; then
          NZ_RULE_REASON="the pattern '$pat' matches this shell's own command line, so the wait never ends"
          NZ_RULE_FIX="put a bracket in the pattern so it cannot match itself, e.g. pgrep -f '[${pat:0:1}]${pat:1}', or use a PID from the Ledger (nz run)"
          return 0
        fi
        ;;
    esac
  done <<EOF2
$(nz_rules_words "$cmd")
EOF2
  return 1
}

# Convert a sleep argument (number with optional s/m/h/d suffix) to seconds.
nz_rules_seconds() {
  awk -v a="$1" 'BEGIN {
    n = a; u = 1
    if (a ~ /^(inf|infinity)$/) { print 999999999; exit }
    if (a ~ /[smhd]$/) {
      s = substr(a, length(a))
      n = substr(a, 1, length(a) - 1)
      u = (s == "m") ? 60 : (s == "h") ? 3600 : (s == "d") ? 86400 : 1
    }
    if (n !~ /^[0-9]*\.?[0-9]+$/) { print 0; exit }
    print n * u
  }'
}

# Succeed when the number is over 600.
nz_rules_over_limit() {
  [[ "$(awk -v t="$1" 'BEGIN{print (t>600)}')" == 1 ]]
}

# long-sleep: sleep over 600 seconds (arguments add up).
nz_rule_long_sleep() {
  local cmd="$1" word insleep=0 total=0 secs hit=0 wrapped=0
  while IFS= read -r word; do
    if [[ "$word" == ";" ]]; then
      if (( insleep )) && nz_rules_over_limit "$total"; then hit=1; fi
      insleep=0; total=0; wrapped=0; continue
    fi
    if (( insleep )); then
      secs="$(nz_rules_seconds "$word")"
      total="$(awk -v t="$total" -v s="$secs" 'BEGIN{print t+s}')"
    elif [[ "${word##*/}" == "timeout" || "${word##*/}" == "gtimeout" ]]; then
      wrapped=1
    elif (( wrapped )); then
      : # a sleep under timeout is bounded by it
    elif [[ "${word##*/}" == "sleep" ]]; then
      insleep=1; total=0
    fi
  done <<EOF2
$(nz_rules_words "$cmd")
EOF2
  if (( insleep )) && nz_rules_over_limit "$total"; then hit=1; fi
  if (( hit )); then
    NZ_RULE_REASON="sleep of over 600 seconds leaves a waiting process behind"
    NZ_RULE_FIX="sleep 600 or less in a bounded loop, or wrap the wait: timeout 600 <cmd>"
    return 0
  fi
  return 1
}

# unbounded-wait: an until/while loop with no timeout and no count bound.
nz_rule_unbounded_wait() {
  local cmd="$1"
  # Only when until/while is the first word of a command: at the start, or
  # after ; && || | or a newline. Prose like: git commit -m "fix while loop".
  local nl=$'\n'
  local loop="(^|[;&|${nl}])[[:space:]]*(until|while)[[:space:]]"
  [[ "$cmd" =~ $loop ]] || return 1
  # Not a wait: reading input.
  local readloop='(until|while)[[:space:]]+(IFS=[^[:space:]]*[[:space:]]+)?(read|getopts)[[:space:]]'
  [[ "$cmd" =~ $readloop ]] && return 1
  # Bounded: a timeout, a counter, a for loop or a sequence. Heuristic: it
  # looks anywhere in the command, so a bound word that belongs to another
  # command (or sits in a string or comment) hides a real unbounded loop, and
  # a counter that is never changed still counts as a bound.
  local bound='(^|[^[:alnum:]_-])(timeout|gtimeout|seq|for)[[:space:]]|[[:space:]]-(lt|le|gt|ge)[[:space:]]|\(\(|\+\+|\+=|SECONDS|[[:space:]]let[[:space:]]'
  [[ "$cmd" =~ $bound ]] && return 1
  NZ_RULE_REASON="an until/while loop with no timeout and no count can wait forever"
  NZ_RULE_FIX="bound it: for i in \$(seq 1 30); do <check> && break; sleep 2; done, or timeout 60 bash -c '<loop>'"
  return 0
}

# Run every rule over the command. Print the first denial the user has not
# allowed and return 2; return 0 when allowed.
nz_check() {
  local cmd="$*" rule fn
  for rule in self-match-wait long-sleep unbounded-wait; do
    fn="nz_rule_${rule//-/_}"
    NZ_RULE_REASON=""; NZ_RULE_FIX=""
    if "$fn" "$cmd"; then
      nz_rule_allowed "$rule" && continue
      printf 'no-zombies: denied by rule %s: %s\n' "$rule" "$NZ_RULE_REASON"
      printf 'Fix: %s\n' "$NZ_RULE_FIX"
      # Codex hooks get its daemon's environment, not the user's shell.
      if [[ "${NZ_HOST:-}" == codex ]]; then
        printf 'Allow (user only): add the line "allow %s" to ~/.config/no-zombies/config\n' "$rule"
      else
        printf 'Allow (user only): export NZ_ALLOW=%s or add the line "allow %s" to ~/.config/no-zombies/config\n' "$rule" "$rule"
      fi
      return 2
    fi
  done
  return 0
}
