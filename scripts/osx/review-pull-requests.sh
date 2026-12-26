#!/bin/bash
# Runs the review-pull-requests skill unattended, daily at 5:15 and 18:15, from
# LaunchAgents/com.dblock.review-pull-requests.plist. Reports go to ~/Library/Logs/review-pull-requests.
#
# Usage: review-pull-requests.sh [--dry-run] [--since YYYY-MM-DD] [--pr owner/repo#N]
#   --dry-run  Review, but change nothing on GitHub, and report what would be done.
#   --since    Also take pull requests updated since this date, when it is before the first run.
#   --pr       Review only this pull request.

# Parsed in full before running, so that changes to this file mid-run don't break the run.
{
set -euo pipefail

# Shared functions: alert, notify, and lock_sweep.
source "$(dirname "${BASH_SOURCE[0]}")/sweep-lib.sh"

log_dir="$HOME/Library/Logs/review-pull-requests"
lock_sweep "$log_dir"

suffix=""
for arg in "$@"; do
  [[ "$arg" == "--dry-run" ]] && suffix="-dry-run"
done
report="$log_dir/$(date +%F-%H%M)$suffix.md"
errors="$log_dir/last-errors.txt"

echo "$(date '+%F %T'): Starting sweep, writing $report."
status=0
summary="$(caffeinate -i python3 -I "$(dirname "${BASH_SOURCE[0]}")/../../agents/skills/review-pull-requests/review.py" \
  "$@" --report "$report" 2> "$errors")" || status=$?
cat "$errors" >&2
# Without a report, such as when GitHub can't be reached, the alert opens the errors instead.
[[ -s "$report" ]] || report="$errors"
echo "$(date '+%F %T'): Sweep finished with status $status: ${summary:-nothing changed}."

if (( status != 0 )); then
  # The alert holds the lock, and the next run is 11 hours after the evening one, so give up after 8.
  alert "Pull request review failed" "${summary:-The sweep exited with status $status.}" "$report" 28800
elif [[ -n "$summary" ]]; then
  notify review-pull-requests "$summary; report in $report."
fi
exit "$status"
}
