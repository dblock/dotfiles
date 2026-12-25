#!/bin/bash
# Runs the improve-ci skill unattended with Claude Code, every Sunday, from
# LaunchAgents/com.dblock.improve-ci.plist. Reports go to ~/Library/Logs/improve-ci.
#
# Usage: improve-ci.sh [--dry-run]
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

# Shared functions: alert, notify, lock_sweep, run_claude, and count_results.
source "$(dirname "${BASH_SOURCE[0]}")/sweep-lib.sh"

log_dir="$HOME/Library/Logs/improve-ci"
lock_sweep "$log_dir"
mkdir -p "$log_dir/verdicts"

# One line per project a sweep finished or could not start; the skill describes the format. This script reads it to tell
# whether the sweep did any work.
history="$log_dir/history.tsv"
touch "$history"
order="Judge at most 20 projects: those without a saved verdict in $log_dir/verdicts first, then those with the oldest verdict, and within the same date the most recently active first. Projects with a missing or dirty checkout do not use up a place, so list them in the report and take the next one."

# Falls back to gh over HTTPS when SSH to GitHub fails; see bash/bin/github-ssh-fallback.
source "$(dirname "${BASH_SOURCE[0]}")/../../bash/bin/github-ssh-fallback"

# Headless runs wait for background subagents only 10 idle minutes by default; a sweep takes hours. Long test runs
# that exceed the Bash timeout move to the background, which can end a headless run early.
export CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS="${CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS:-28800000}"
export BASH_DEFAULT_TIMEOUT_MS="${BASH_DEFAULT_TIMEOUT_MS:-600000}"

if $dry_run; then
  report="$log_dir/$(date +%F)-dry-run.md"
  prompt="/improve-ci Dry run, unattended: nobody can answer questions. Do only Choose Projects, change nothing in any checkout or on GitHub, judge nothing, and report the active projects with their checkout paths, the missing checkouts, the projects with a saved verdict, and the projects a sweep would judge now, in order. $order"
else
  report="$log_dir/$(date +%F).md"
  prompt="/improve-ci Unattended scheduled run: nobody can answer questions. Do not ask about missing checkouts or authentication, and list them in the report instead. If GITHUB_SSH_FALLBACK is set, SSH to GitHub is unavailable and git already uses gh over HTTPS; keep using git and gh as usual and never ask about SSH or authentication. $order Run at most 4 judging subagents at a time. Then improve at most 10 projects, 3 at a time, and also consider saved improve verdicts that no sweep has acted on yet; list the rest as deferred in the report. Never merge a PR. As soon as each project finishes, append its line to $history yourself, not from a subagent, with today's date as YYYY-MM-DD and the format in the Record section. Use blocked when something outside the project stopped it, such as GitHub access or a usage limit. Never change or remove existing lines. If every project has a current verdict and there is nothing to improve, append one line with - as the project and leave alone as the result. Wait for every background subagent and CI watch to finish, then write the full final report to $report, and update that file if anything changes afterwards."
fi

echo "$(date '+%F %T'): Starting sweep, writing $report."
history_lines="$(wc -l < "$history")"
run_claude "$prompt" "$report" 50 --add-dir "$log_dir"

summary=""
problem="The sweep exited with status $status."
if ! $dry_run; then
  improved="$(count_results "$history" "$history_lines" improved)"
  not_faster="$(count_results "$history" "$history_lines" "not faster")"
  leave_alone="$(count_results "$history" "$history_lines" "leave alone")"
  needs_you="$(count_results "$history" "$history_lines" "needs you")"
  failed="$(count_results "$history" "$history_lines" failed)"
  blocked="$(count_results "$history" "$history_lines" blocked)"
  summary=": $improved improved, $not_faster not faster, $leave_alone left alone, $needs_you need you, $failed failed, $blocked blocked"
  # Claude exits 0 when it reports that it could not do the work, so a sweep that completed no project is a failure.
  if (( status == 0 && improved + not_faster + leave_alone + needs_you == 0 )); then
    status=1
    problem="The sweep completed no projects$summary."
  fi
fi
echo "$(date '+%F %T'): Sweep finished with status $status$summary${cost:+, cost \$$cost}."

if (( status == 0 )); then
  notify improve-ci "Sweep finished$summary${cost:+, cost \$$cost}; report in $report."
else
  alert "CI sweep failed" "$problem" "$report"
fi
exit "$status"
}
