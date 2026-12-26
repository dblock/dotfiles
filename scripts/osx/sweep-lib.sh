#!/bin/bash
# Functions shared by the scheduled jobs in this directory. Source it; it does nothing by itself.
# shellcheck disable=SC2034 # The scripts that source this read the globals status and cost.

# Shows an alert that stays until dismissed, with a button to open a file, unless running in a terminal, which shows
# the error already. It gives up after 12 hours, or the given number of seconds, so a scheduled job never waits for its
# next run.
# Usage: alert <title> <message> <file> [seconds]
alert() {
  local title="$1" message="$2" file="$3" seconds="${4:-43200}"
  [[ -t 2 ]] && return 0
  osascript -e 'on run argv' \
    -e 'set answer to display alert (item 1 of argv) message (item 2 of argv) as critical buttons {"Dismiss", "Open"} default button "Open" giving up after ((item 4 of argv) as integer)' \
    -e 'if button returned of answer is "Open" then do shell script "open " & quoted form of (item 3 of argv)' \
    -e 'end run' "$title" "$message" "$file" "$seconds" > /dev/null 2>&1 || true
}

# Usage: notify <title> <message>
notify() {
  osascript -e "display notification \"$2\" with title \"$1\"" > /dev/null 2>&1 || true
}

# Allows one sweep at a time, and exits when another is running. A lock left by a process that is no longer running is
# stale. Sets the global lock, which is removed on exit.
# Usage: lock_sweep <log directory>
lock_sweep() {
  mkdir -p "$1"
  lock="$1/.lock"
  if [[ -f "$lock" ]] && kill -0 "$(cat "$lock")" 2>/dev/null; then
    echo "$(date '+%F %T'): Another sweep is running as process $(cat "$lock")." >&2
    exit 1
  fi
  echo $$ > "$lock"
  trap 'rm -f "$lock"' EXIT
}

# Runs Claude Code unattended in ~/source, saving its JSON output next to the report. Sets the globals status, to its
# exit status, and cost, to the estimated cost in dollars, or nothing when it is unknown.
# Usage: run_claude <prompt> <report> <maximum budget in dollars> [claude option...]
run_claude() {
  local prompt="$1" report="$2" budget="$3" json="${2%.md}.json" claude_bin
  shift 3
  claude_bin="$(command -v claude || echo "$HOME/.local/bin/claude")"
  # Use the Claude subscription login, never an API key that happens to be in the environment.
  unset ANTHROPIC_API_KEY
  # Sonnet 5.5 has a native 1M window; this holds it to 200K, which cuts the cache reads that dominated the cost.
  export CLAUDE_CODE_DISABLE_1M_CONTEXT=1
  # Version managers loaded by the login shell, such as gvm, redefine cd.
  builtin cd "$HOME/source" || return
  # Claude may write the report itself; remove one from an earlier run today so that it can't pass for this run's.
  rm -f "$report"
  status=0
  # Auto mode approves routine actions with a safety classifier, and denies, rather than prompts for, anything else.
  # The budget is a safety net well above the expected cost; the estimate is client-side and can be passed.
  caffeinate -i "$claude_bin" -p "$prompt" --model sonnet --max-budget-usd "$budget" --permission-mode auto \
    --permission-prompts none "$@" --output-format json > "$json" || status=$?
  # Fall back to the last message, which is not always the report, when Claude wrote none.
  [[ -s "$report" ]] || jq -r '.result // empty' "$json" > "$report" 2>/dev/null || true
  cost="$(jq -r '.total_cost_usd // empty' "$json" 2>/dev/null || true)"
}

# Counts the lines with a result in a history file of tab-separated date, owner/repo, and result, after the given number
# of lines.
# Usage: count_results <history file> <lines to skip> <result>
count_results() {
  tail -n "+$(($2 + 1))" "$1" | awk -F '\t' -v result="$3" '$3 == result { n++ } END { print n + 0 }'
}
