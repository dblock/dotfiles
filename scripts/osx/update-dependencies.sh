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

# Shared functions: alert, notify, lock_sweep, run_claude, and count_results.
source "$(dirname "${BASH_SOURCE[0]}")/sweep-lib.sh"

log_dir="$HOME/Library/Logs/update-dependencies"
checkout="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../agents/skills/update-dependencies" && pwd)/checkout.sh"
lock_sweep "$log_dir"

# One line per project a sweep finished or could not start: date, owner/repo, and result, separated by tabs. The sweep
# reads it to take the projects that have waited longest, and this script reads it to tell whether the sweep did any work.
history="$log_dir/history.tsv"
touch "$history"
order="Order active projects by their last line in $history whose result is not blocked: projects without one first, then the oldest date first, and within the same date the most recently active first. Take the first 25 whose checkouts exist and are clean; projects with a missing or dirty checkout do not use up a place, so list them in the report and take the next one."

# One line per project skipped because of uncommitted changes: date and owner/repo, separated by a tab.
dirty="$log_dir/dirty.tsv"
touch "$dirty"

# Falls back to gh over HTTPS when SSH to GitHub fails; see bash/bin/github-ssh-fallback.
source "$(dirname "${BASH_SOURCE[0]}")/../../bash/bin/github-ssh-fallback"

# Headless runs wait for background subagents only 10 idle minutes by default; a sweep takes hours. Long test runs
# that exceed the Bash timeout move to the background, which can end a headless run early.
export CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS="${CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS:-28800000}"
export BASH_DEFAULT_TIMEOUT_MS="${BASH_DEFAULT_TIMEOUT_MS:-600000}"

if $dry_run; then
  report="$log_dir/$(date +%F)-dry-run.md"
  prompt="/update-dependencies Dry run, unattended: nobody can answer questions. Do only Discover Projects and Locate Checkouts, change nothing in any checkout or on GitHub, and report the active, dormant, and inactive counts, the active projects with their checkout paths, the missing checkouts, and the projects a sweep would take now, in order. $order"
else
  report="$log_dir/$(date +%F).md"
  prompt="/update-dependencies Unattended scheduled run: nobody can answer questions. Sweep active projects only; do not ask about dormant projects, missing checkouts, or authentication, and list them in the report instead. If GITHUB_SSH_FALLBACK is set, SSH to GitHub is unavailable and git already uses gh over HTTPS; keep using git and gh as usual and never ask about SSH or authentication. If doctl is not authenticated, continue without App Platform data. Run at most 4 subagents at a time and sweep at most 25 projects; list the rest as deferred in the report. $order As soon as each project finishes, append one line to $history yourself, not from a subagent, with today's date as YYYY-MM-DD, owner/repo, and the result, separated by tabs. The result is updated when a PR was opened, current when there was nothing to update, failed when the updates did not pass or the project could not be completed, or blocked when something outside the project stopped it, such as GitHub access or a usage limit. Also append one line to $dirty for every active project skipped because its checkout has uncommitted or untracked changes, with today's date and owner/repo, separated by a tab. Never change or remove existing lines in either file. Wait for every background subagent and CI watch to finish, then write the full final report to $report, and update that file if anything changes afterwards."
fi

echo "$(date '+%F %T'): Starting sweep, writing $report."
history_lines="$(wc -l < "$history")"
previous="$(awk -F '\t' -v today="$(date +%F)" '$1 != today { last = $1 } END { print last }' "$history")"
# A directory of its own, so that this run never touches the checkouts of a sweep started by hand.
SWEEP_CHECKOUTS_DIR="$(mktemp -d || true)"
# checkout.sh takes an empty value for its default directory, which is where a sweep started by hand keeps its records.
if [[ -z "$SWEEP_CHECKOUTS_DIR" || ! -d "$SWEEP_CHECKOUTS_DIR" ]]; then
  problem="Could not create a temporary directory for the checkout records, so the sweep did not start."
  echo "$(date '+%F %T'): $problem" >&2
  alert "Dependency sweep failed" "$problem" "$log_dir"
  exit 1
fi
export SWEEP_CHECKOUTS_DIR
run_claude "$prompt" "$report" 100 --add-dir "$log_dir"

summary=""
problem="The sweep exited with status $status."
if ! $dry_run; then
  # A sweep that stopped partway leaves checkouts with uncommitted changes, which every later sweep would skip.
  returned="$("$checkout" finish --all 2>&1 || true)"
  if [[ -n "$returned" ]]; then
    echo "$returned"
    printf '\n## Checkouts the Sweep Left Behind\n\n%s\n' "$(printf '%s\n' "$returned" | sed 's/^/- /')" >> "$report"
  fi
  # Projects skipped for uncommitted changes in this sweep and the previous one stay skipped until someone clears them.
  stuck="$(awk -F '\t' -v today="$(date +%F)" -v previous="$previous" \
    '$1 == previous { before[$2] } $1 == today && $2 in before && !seen[$2]++ { print "- " $2 }' "$dirty")"
  stuck_count="$(grep -c . <<< "$stuck" || true)"
  if (( stuck_count > 0 )); then
    printf '\n## Stuck Projects\n\nSkipped for uncommitted changes in this sweep and the previous one, on %s:\n\n%s\n' \
      "$previous" "$stuck" >> "$report"
  fi
  updated="$(count_results "$history" "$history_lines" updated)"
  current="$(count_results "$history" "$history_lines" current)"
  failed="$(count_results "$history" "$history_lines" failed)"
  blocked="$(count_results "$history" "$history_lines" blocked)"
  summary=": $updated updated, $current current, $failed failed, $blocked blocked"
  (( stuck_count == 0 )) || summary="$summary, $stuck_count stuck"
  # Claude exits 0 when it reports that it could not do the work, so a sweep that completed no project is a failure.
  if (( status == 0 && updated + current == 0 )); then
    status=1
    problem="The sweep completed no projects$summary."
  fi
fi
rm -rf "${SWEEP_CHECKOUTS_DIR:?}"
echo "$(date '+%F %T'): Sweep finished with status $status$summary${cost:+, cost \$$cost}."

if (( status == 0 )); then
  notify update-dependencies "Sweep finished$summary${cost:+, cost \$$cost}; report in $report."
else
  alert "Dependency sweep failed" "$problem" "$report"
fi
exit "$status"
}
