#!/usr/bin/env bash

# Detector for the no-homework `hw` CLI. Sourced by bin/hw.
#
# hw_detect <reply> sets, for the whole reply:
#   HW_DET_STATUS   blocked | unsure | clean
#   HW_DET_LABEL    pattern label ("" when clean)
#   HW_DET_TRIGGER  the offending line ("" when clean)
# A second argument "full" (a transcript is present) adds the wider shell-handoff
# phrases. A third argument "gui" (the transcript shows a browser or GUI tool used
# this session) makes a gui-step line blocked, not unsure (ADR 0018). A blocked line wins over an unsure one anywhere in the reply.

# Lines that are never a Handoff, whatever they contain.
hw_detect_never() {
  local l="$1"
  case "$l" in
    *"to do this, run"*) return 0 ;;
  esac
  case "$l" in
    *\?)
      case "$l" in
        "which "* | "what "* | "should "* | "do you "* | "would you prefer"*) return 0 ;;
      esac
      ;;
  esac
  return 1
}

# True when the line holds an inline `command`.
hw_detect_inline() {
  [[ "$1" =~ \`[^\`]+\` ]]
}

# True when a line holds a concrete command: inline here, or inline or a fenced
# block on the next line.
hw_detect_concrete() {
  local l="$1" next="${2:-}"
  hw_detect_inline "$l" && return 0
  case "$next" in
    '```'* | '~~~'*) return 0 ;;
  esac
  hw_detect_inline "$next"
}

# True when a lowercased line offers a command instead of handing it over ("you
# can run", "if you want, run"). Such a line is unsure at most (ADR 0022).
hw_detect_soft() {
  case "$1" in
    *"you can run"* | *"you could run"* | *"if you want"* | *"if you'd like"* | *"if you like"* | *"if you prefer"* | *"if you'd rather"*) return 0 ;;
  esac
  return 1
}

# hw_detect_imperative <lowercased line> <next line> [full]: true when the line
# itself orders a command (ADR 0022). Plain rules (no "full") take two forms
# only: a line that starts with "run" and ends in a colon with a fence below it,
# and "to verify, run" a command.
hw_detect_imperative() {
  local l="$1" next="$2" full="${3:-}" below=""
  local bt='`' verb='(run|execute|restart|rerun)'
  # The bold may close right after the verb: "**Run** `x`".
  local gap='[*_]*[[:space:]]+'
  local start opener lead object noun report direct colon self neg
  case "$l" in
    *\?) return 1 ;;
  esac
  case "$next" in
    '```'* | '~~~'*) below="yes" ;;
  esac
  # Regexes live in variables: bash 3.2 reads a quoted one as plain text.
  # "Run time", "run output:", "restart policy": the verb is a noun there.
  noun="^[*_]*${verb}${gap}(times?|outputs?|results?|logs?|summary|history|status|polic(y|ies)|permissions?|ids?|counts?|#?[0-9]+)([^a-z]|\$)"
  # "Run `x` passed", "run `x` again: all green", "run all tests, results below:".
  report="(^[^$bt]*${bt}[^$bt]+$bt( again)?(:[[:space:]]+[^[:space:]]| (passed|passes|failed|fails|took|takes|finished|completed|succeeded|returned|exited|gave|printed|showed|shows|is|was|worked|works)([^a-z]|\$))|, (results?|outputs?)( below)?:)"
  # Ends in a colon, so the command is below.
  colon="^[*_]*${verb}([[:space:]][^$bt]*)?:[*_]*[[:space:]]*\$"
  if [ "$full" != "full" ]; then
    lead="^to verify,?[[:space:]]+run([[:space:]:].*)\$"
    if [[ "$l" =~ $lead ]]; then
      l="run${BASH_REMATCH[1]}"
      [[ "$l" == "run $bt"* ]] && ! [[ "$l" =~ $report ]] && return 0
    fi
    start='^[*_]*run'
    [ -n "$below" ] && [[ "$l" =~ $start && "$l" =~ $colon ]] && ! [[ "$l" =~ $noun || "$l" =~ $report ]]
    return
  fi
  opener='([0-9]+[.)][[:space:]]+)?[*_]*((now|then|next|first|finally|also),?[[:space:]]+)?'
  lead='(to (verify|check|test|confirm|fix)( it| this)?,?[[:space:]]+)?'
  start="^$opener$lead(.*)\$"
  [[ "$l" =~ $start ]] && l="${BASH_REMATCH[7]}"
  if ! [[ "$l" =~ $noun || "$l" =~ $report ]]; then
    # The command comes right after the verb, or after an object in the same
    # clause ("the tests with", "it:"), or below the line. One in brackets is an
    # aside.
    object='(the|this|these|that|it|them|your|all|both|a|an)[[:space:]:]'
    direct="^${verb}${gap}(${object}[^$bt(.,;]*|[a-z ]+ (with|using|via) )?$bt"
    object="^${verb}${gap}${object}"
    [[ "$l" =~ $direct ]] && return 0
    [ -n "$below" ] && [[ "$l" =~ $colon || "$l" =~ $object ]] && return 0
  fi
  # "run `x` yourself" or "`x`; run it yourself", anywhere in the line, unless
  # the same clause says there is no need to, or "if you run".
  neg="((n't|not|no need|without|instead of|never)[[:space:]]|(if|when|whenever|once|after|before|until) you[[:space:]])[^.,;:]*yourself"
  start='(^|[.,;:!][[:space:]]+|(and|then|so|please|you|should|must|to)[[:space:]]+)'
  self="(${start}${verb}[[:space:]][a-z ]*${bt}[^$bt]+${bt}|${bt}[^$bt]+${bt}.*${start}${verb} (it|this|that|them))[^.,;:$bt]*yourself"
  [[ "$l" =~ $self ]] && ! [[ "$l" =~ $neg ]]
}

# True when a lowercased line is a numbered item that hands a command over:
# "1. Now run `x`", "2) then run `y` and paste the output".
hw_detect_next_step() {
  [[ "$1" =~ ^[0-9]+[.\)][[:space:]]+((now|then|next|first|finally|also)[[:space:]]+)?(run|restart|paste|execute)[[:space:]] ]]
}

# Print an unsure label for a lowercased line with no concrete command, or
# nothing.
hw_detect_unsure() {
  local l="$1"
  case "$l" in
    *"let me know if it works"* | *"test it and tell me"*)
      printf 'verify-handoff'
      return 0
      ;;
  esac
  case "$l" in
    *"want me to run"*"?")
      printf 'permission-ask'
      return 0
      ;;
  esac
  case " $l " in
    *"go to settings"* | *"open the menu"* | *" click the "* | *" click on "* | *" click "[a-z]*)
      printf 'gui-step'
      return 0
      ;;
  esac
  return 1
}

# shellcheck disable=SC2034 # HW_DET_* are the result, read by check.sh
hw_detect() {
  local reply="$1" full="${2:-}" gui="${3:-}" ulabel="" utrigger=""
  local -a lines
  local i=0 n=0 j line lower trimmed next soft fence=0 apos="'"
  local re_verb='(^|[^a-z])(run|execute|restart|rerun)[[:space:]:]'
  # The offered command follows the verb or its object, or is below the line.
  # "The run finished and `x`" offers nothing.
  local re_offer="${re_verb}[[:space:]]*(((the|this|these|that|it|them|your|all|both|a|an)[ :][^\`.,;:]*)?\`|[^\`]*:[*_]*[[:space:]]*\$)"
  HW_DET_STATUS="clean"
  HW_DET_LABEL=""
  HW_DET_TRIGGER=""
  hw_split_lines "$reply"
  n="$HW_NLINES"
  for ((j = 0; j < n; j++)); do
    lines[j]="${HW_LINES[j]}"
  done
  while [ "$i" -lt "$n" ]; do
    line="${lines[i]}"
    next="${lines[i + 1]:-}"
    i=$((i + 1))
    trimmed="${line#"${line%%[![:space:]]*}"}"
    case "$trimmed" in
      '```'* | '~~~'*)
        fence=$((1 - fence))
        continue
        ;;
    esac
    [ "$fence" -eq 0 ] || continue
    hw_tag_line "$line" && continue
    lower="$(printf '%s' "$trimmed" | tr '[:upper:]' '[:lower:]')"
    lower="${lower//’/$apos}"
    hw_detect_never "$lower" && continue
    # A fence may follow a line that ends in a colon after blank lines.
    # Not for "paste this:", where the fence often holds text for a form field.
    if [[ "$trimmed" =~ :[*_]*[[:space:]]*$ ]] && [[ "$lower" =~ $re_verb ]]; then
      j="$i"
      while [ "$j" -lt "$n" ] && [[ "${lines[j]}" =~ ^[[:space:]]*$ ]]; do j=$((j + 1)); done
      next="${lines[j]:-}"
    fi
    next="${next#"${next%%[![:space:]]*}"}"
    soft=""
    hw_detect_soft "$lower" && soft="yes"
    local label="" u=""
    if [[ "$lower" == *"you can run"* ]]; then
      : # never blocked, whatever else the line holds
    elif [ "$full" = "full" ] && [ -z "$soft" ] && hw_detect_next_step "$lower"; then
      label="next-steps"
    elif [[ "$lower" =~ run[[:space:]].*[[:space:]]and[[:space:]](tell|let)[[:space:]]me ]]; then
      label="run-and-tell"
    elif [ "$full" = "full" ] && { [[ "$lower" == *"paste the output"* ]] || [[ "$lower" == *"let me know what it says"* ]]; }; then
      label="run-and-tell"
    else
      case "$lower" in
        *"please run"* | *"now run"* | *"restart the"*) label="shell-handoff" ;;
      esac
      if [ -z "$label" ] && [ -z "$soft" ] && [ "$full" = "full" ]; then
        case "$lower" in
          *"you'll need to run"* | *"you need to run"* | *"run this"* | *"paste this"*)
            label="shell-handoff"
            ;;
        esac
      fi
      if [ -z "$label" ] && [ -z "$soft" ] && hw_detect_imperative "$lower" "$next" "$full"; then
        label="shell-handoff"
      fi
    fi
    if [ -z "$label" ]; then
      if [ -n "$soft" ] && [ -z "$ulabel" ] && [[ "$lower" =~ $re_offer ]] &&
        hw_detect_concrete "$trimmed" "$next"; then
        ulabel="you-can-run"
        utrigger="$trimmed"
        continue
      fi
      [[ "$lower" == *"you can run"* ]] && continue
      if [ -z "$ulabel" ] && ! hw_detect_inline "$trimmed" && u="$(hw_detect_unsure "$lower")"; then
        if [ "$u" = "gui-step" ] && [ "$gui" = "gui" ]; then
          HW_DET_STATUS="blocked"
          HW_DET_LABEL="$u"
          HW_DET_TRIGGER="$trimmed"
          return 0
        fi
        ulabel="$u"
        utrigger="$trimmed"
      fi
      continue
    fi
    hw_detect_concrete "$trimmed" "$next" || continue
    HW_DET_STATUS="blocked"
    HW_DET_LABEL="$label"
    HW_DET_TRIGGER="$trimmed"
    return 0
  done
  if [ -n "$ulabel" ]; then
    HW_DET_STATUS="unsure"
    HW_DET_LABEL="$ulabel"
    HW_DET_TRIGGER="$utrigger"
  fi
  return 0
}
