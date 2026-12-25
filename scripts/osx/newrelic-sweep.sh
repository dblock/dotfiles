#!/bin/bash
# Runs the newrelic-sweep skill unattended with Claude Code, every Saturday, from
# LaunchAgents/com.dblock.newrelic-sweep.plist. It only reports: it opens no PRs and changes nothing.
# Reports go to ~/Library/Logs/newrelic-sweep.
#
# Usage: newrelic-sweep.sh [--dry-run]
#   --dry-run  Verify New Relic access and discover apps only, changing nothing.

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

log_dir="$HOME/Library/Logs/newrelic-sweep"
lock_sweep "$log_dir"

if $dry_run; then
  report="$log_dir/$(date +%F)-dry-run.md"
  prompt="/newrelic-sweep Dry run, unattended: nobody can answer questions. Do only Credentials and Discover Apps, change nothing, and report whether New Relic access works, the included and excluded apps by name, and the apps without a local checkout."
else
  report="$log_dir/$(date +%F).md"
  prompt="/newrelic-sweep Unattended scheduled run: nobody can answer questions. Report only: run Collect, Triage, and Check for Existing Work, then stop. Do not fix anything, open PRs, or change config, DigitalOcean, or New Relic. If access or doctl authentication fails, say so in the report instead of asking. Compare with the previous report in $log_dir when one exists. End with the triage table, new or worsening findings first."
fi

echo "$(date '+%F %T'): Starting sweep, writing $report."
run_claude "$prompt" "$report" 10
# shellcheck disable=SC2154 # run_claude sets status.
echo "$(date '+%F %T'): Sweep finished with status $status${cost:+, cost \$$cost}."

if (( status == 0 )); then
  notify newrelic-sweep "Sweep finished${cost:+, cost \$$cost}; report in $report."
else
  notify newrelic-sweep "Sweep failed with status $status; see $report."
fi
exit "$status"
}
