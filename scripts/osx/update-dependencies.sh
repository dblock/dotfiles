#!/bin/bash
# Runs the update-dependencies skill unattended with Claude Code, every Saturday, from
# LaunchAgents/com.dblock.update-dependencies.plist. Reports go to ~/Library/Logs/update-dependencies.
#
# Usage: update-dependencies.sh [--dry-run]
#   --dry-run  Discover projects and locate checkouts only, changing nothing.

# Parsed in full before running, so that changes to this file mid-run don't break the run.
{
set -euo pipefail

dry_run=false
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=true ;;
    *) echo "Unknown option: $arg." >&2; exit 2 ;;
  esac
done

log_dir="$HOME/Library/Logs/update-dependencies"
mkdir -p "$log_dir"
# Allow one sweep at a time; a lock left by a process that is no longer running is stale.
lock="$log_dir/.lock"
if [[ -f "$lock" ]] && kill -0 "$(cat "$lock")" 2>/dev/null; then
  echo "$(date '+%F %T'): Another sweep is running as process $(cat "$lock")." >&2
  exit 1
fi
echo $$ > "$lock"
trap 'rm -f "$lock"' EXIT

# One line per project a sweep finished or could not start: date, owner/repo, and result, separated by tabs. The sweep
# reads it to take the projects that have waited longest, and this script reads it to tell whether the sweep did any work.
history="$log_dir/history.tsv"
touch "$history"
order="Order active projects by their last line in $history whose result is not blocked: projects without one first, then the oldest date first, and within the same date the most recently active first. Take the first 25 whose checkouts exist and are clean; projects with a missing or dirty checkout do not use up a place, so list them in the report and take the next one."

# Shows an alert that stays until dismissed, with a button to open a file, unless running in a terminal, which shows
# the error already. It gives up after 12 hours, so a scheduled job never waits for its next run.
alert() {
  local title="$1" message="$2" file="$3"
  [[ -t 2 ]] && return 0
  osascript -e 'on run argv' \
    -e 'set answer to display alert (item 1 of argv) message (item 2 of argv) as critical buttons {"Dismiss", "Open"} default button "Open" giving up after 43200' \
    -e 'if button returned of answer is "Open" then do shell script "open " & quoted form of (item 3 of argv)' \
    -e 'end run' "$title" "$message" "$file" > /dev/null 2>&1 || true
}

notify() {
  osascript -e "display notification \"$2\" with title \"$1\"" > /dev/null 2>&1 || true
}

# Falls back to gh over HTTPS when SSH to GitHub fails; see bash/bin/github-ssh-fallback.
source "$(dirname "${BASH_SOURCE[0]}")/../../bash/bin/github-ssh-fallback"

claude_bin="$(command -v claude || echo "$HOME/.local/bin/claude")"

# Use the Claude subscription login, never an API key that happens to be in the environment.
unset ANTHROPIC_API_KEY
# Headless runs wait for background subagents only 10 idle minutes by default; a sweep takes hours. Long test runs
# that exceed the Bash timeout move to the background, which can end a headless run early.
export CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS="${CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS:-28800000}"
# Sonnet 5.5 has a native 1M window; this holds it to 200K, which cuts the cache reads that dominated the cost.
export CLAUDE_CODE_DISABLE_1M_CONTEXT=1
export BASH_DEFAULT_TIMEOUT_MS="${BASH_DEFAULT_TIMEOUT_MS:-600000}"

if $dry_run; then
  report="$log_dir/$(date +%F)-dry-run.md"
  prompt="/update-dependencies Dry run, unattended: nobody can answer questions. Do only Discover Projects and Locate Checkouts, change nothing in any checkout or on GitHub, and report the active, dormant, and inactive counts, the active projects with their checkout paths, the missing checkouts, and the projects a sweep would take now, in order. $order"
else
  report="$log_dir/$(date +%F).md"
  prompt="/update-dependencies Unattended scheduled run: nobody can answer questions. Sweep active projects only; do not ask about dormant projects, missing checkouts, or authentication, and list them in the report instead. If GITHUB_SSH_FALLBACK is set, SSH to GitHub is unavailable and git already uses gh over HTTPS; keep using git and gh as usual and never ask about SSH or authentication. If doctl is not authenticated, continue without App Platform data. Run at most 4 subagents at a time and sweep at most 25 projects; list the rest as deferred in the report. $order As soon as each project finishes, append one line to $history yourself, not from a subagent, with today's date as YYYY-MM-DD, owner/repo, and the result, separated by tabs. The result is updated when a PR was opened, current when there was nothing to update, failed when the updates did not pass or the project could not be completed, or blocked when something outside the project stopped it, such as GitHub access or a usage limit. Never change or remove existing lines. Wait for every background subagent and CI watch to finish, then write the full final report to $report, and update that file if anything changes afterwards."
fi

echo "$(date '+%F %T'): Starting sweep, writing $report."
# Version managers loaded by the login shell, such as gvm, redefine cd.
builtin cd "$HOME/source"
status=0
json="${report%.md}.json"
# The sweep writes the report itself; remove one from an earlier run today so that it can't pass for this run's.
rm -f "$report"
history_lines="$(wc -l < "$history")"
# Auto mode approves routine actions with a safety classifier, and denies, rather than prompts for, anything else.
# Stop at an estimated $100, a safety net well above the expected cost; the estimate is client-side and can be passed.
caffeinate -i "$claude_bin" -p "$prompt" --model sonnet --max-budget-usd 100 --permission-mode auto --permission-prompts none --add-dir "$log_dir" --output-format json \
  > "$json" || status=$?
# Fall back to the last message, which is not always the report, when the sweep wrote none.
[[ -s "$report" ]] || jq -r '.result // empty' "$json" > "$report" 2>/dev/null || true
cost="$(jq -r '.total_cost_usd // empty' "$json" 2>/dev/null || true)"

# Counts the lines this run added to the history with the given result.
count() {
  tail -n "+$((history_lines + 1))" "$history" | awk -F '\t' -v result="$1" '$3 == result { n++ } END { print n + 0 }'
}

summary=""
problem="The sweep exited with status $status."
if ! $dry_run; then
  updated="$(count updated)" current="$(count current)" failed="$(count failed)" blocked="$(count blocked)"
  summary=": $updated updated, $current current, $failed failed, $blocked blocked"
  # Claude exits 0 when it reports that it could not do the work, so a sweep that completed no project is a failure.
  if (( status == 0 && updated + current == 0 )); then
    status=1
    problem="The sweep completed no projects$summary."
  fi
fi
echo "$(date '+%F %T'): Sweep finished with status $status$summary${cost:+, cost \$$cost}."

if (( status == 0 )); then
  notify update-dependencies "Sweep finished$summary${cost:+, cost \$$cost}; report in $report."
else
  alert "Dependency sweep failed" "$problem" "$report"
fi
exit "$status"
}
