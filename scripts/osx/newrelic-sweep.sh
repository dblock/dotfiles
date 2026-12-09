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

log_dir="$HOME/Library/Logs/newrelic-sweep"
mkdir -p "$log_dir"
# Allow one sweep at a time; a lock left by a process that is no longer running is stale.
lock="$log_dir/.lock"
if [[ -f "$lock" ]] && kill -0 "$(cat "$lock")" 2>/dev/null; then
  echo "$(date '+%F %T'): Another sweep is running as process $(cat "$lock")." >&2
  exit 1
fi
echo $$ > "$lock"
trap 'rm -f "$lock"' EXIT

notify() {
  osascript -e "display notification \"$2\" with title \"$1\"" > /dev/null 2>&1 || true
}

claude_bin="$(command -v claude || echo "$HOME/.local/bin/claude")"

# Use the Claude subscription login, never an API key that happens to be in the environment.
unset ANTHROPIC_API_KEY
export CLAUDE_CODE_DISABLE_1M_CONTEXT=1

if $dry_run; then
  report="$log_dir/$(date +%F)-dry-run.md"
  prompt="/newrelic-sweep Dry run, unattended: nobody can answer questions. Do only Credentials and Discover Apps, change nothing, and report whether New Relic access works, the included and excluded apps by name, and the apps without a local checkout."
else
  report="$log_dir/$(date +%F).md"
  prompt="/newrelic-sweep Unattended scheduled run: nobody can answer questions. Report only: run Collect, Triage, and Check for Existing Work, then stop. Do not fix anything, open PRs, or change config, DigitalOcean, or New Relic. If access or doctl authentication fails, say so in the report instead of asking. Compare with the previous report in $log_dir when one exists. End with the triage table, new or worsening findings first."
fi

echo "$(date '+%F %T'): Starting sweep, writing $report."
# Version managers loaded by the login shell, such as gvm, redefine cd.
builtin cd "$HOME/source"
status=0
json="${report%.md}.json"
# Auto mode approves routine read-only actions and denies, rather than prompts for, anything else.
caffeinate -i "$claude_bin" -p "$prompt" --model sonnet --max-budget-usd 10 --permission-mode auto --permission-prompts none --output-format json \
  > "$json" || status=$?
jq -r '.result // empty' "$json" > "$report" 2>/dev/null || true
cost="$(jq -r '.total_cost_usd // empty' "$json" 2>/dev/null || true)"
echo "$(date '+%F %T'): Sweep finished with status $status${cost:+, cost \$$cost}."

if (( status == 0 )); then
  notify newrelic-sweep "Sweep finished${cost:+, cost \$$cost}; report in $report."
else
  notify newrelic-sweep "Sweep failed with status $status; see $report."
fi
exit "$status"
}
