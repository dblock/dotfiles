#!/bin/bash
# Updates the GitHub profile README (https://github.com/dblock/dblock) in ~/source/dblock/master weekly, from
# LaunchAgents/com.dblock.update-profile.plist. scripts/profile.py refreshes star, contributor, and last-updated
# annotations; when it reports projects that qualify but are not listed, or listed ones that no longer qualify, Claude
# Code runs unattended to add, exclude, or remove them following the repository's AGENTS.md. scripts/banner.py then
# redraws the animated contribution graph banners from the current contributions and star total, and their alt text in
# README.md. Once `scripts/profile.py --check` passes, the changes are committed and pushed to master, with a summary
# from update-profile-changes.py in the commit message.
#
# Usage: update-profile.sh [--dry-run]
#   --dry-run  Report what would change, leaving the checkout as it was and without running Claude.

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

repo="$HOME/source/dblock/master"
log_dir="$HOME/Library/Logs/update-profile"
mkdir -p "$log_dir"

log() { echo "$(date '+%F %T'): $*"; }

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

# Logs an error, alerts with a button to open file $2, or the log, and exits.
fail() {
  log "$1" >&2
  alert "Profile update failed" "$1" "${2:-$HOME/Library/Logs/update-profile.log}"
  exit 1
}

# Falls back to gh over HTTPS when SSH to GitHub fails; see bash/bin/github-ssh-fallback.
source "$(dirname "${BASH_SOURCE[0]}")/../../bash/bin/github-ssh-fallback"

# Version managers loaded by the login shell redefine cd.
builtin cd "$repo" || fail "$repo does not exist."
[[ "$(git branch --show-current)" == master ]] || fail "$repo is not on master."
[[ -z "$(git status --porcelain)" ]] || fail "$repo has uncommitted changes."
git pull -q --ff-only origin master < /dev/null || fail "Could not fast-forward $repo to origin/master."

if $dry_run; then
  log "Dry run, changing nothing."
  status=0
  python3 -I scripts/profile.py --check || status=$?
  # The check still refreshes the cache; put it back.
  git checkout -q -- .
  if (( status == 0 )); then log "The profile is up to date."; else log "The profile would change."; fi
  exit 0
fi

summary="$(python3 -I scripts/profile.py)" || fail "scripts/profile.py failed."
echo "$summary"

claude=false
if ! python3 -I scripts/profile.py --offline --check > /dev/null; then
  claude=true
  report="$log_dir/$(date +%F).md"
  json="${report%.md}.json"
  claude_bin="$(command -v claude || echo "$HOME/.local/bin/claude")"
  # Use the Claude subscription login, never an API key that happens to be in the environment.
  unset ANTHROPIC_API_KEY
  prompt="Unattended scheduled run: nobody can answer questions. Update the project list of this GitHub profile README following AGENTS.md. scripts/profile.py just reported:

$summary

Add each project that qualifies but is not listed to its group in README.md with a one-line description based on its repository, following the content rules, or add it to exclude in projects.json with a reason when those rules leave it out. Remove each listed project that no longer qualifies from README.md, or add it to include in projects.json with a reason. Rerun python3 -I scripts/profile.py --offline until its report is empty and python3 -I scripts/profile.py --offline --check passes. Change only README.md and projects.json, and do not commit or push. If GITHUB_SSH_FALLBACK is set, SSH to GitHub is unavailable and git already uses gh over HTTPS; keep using git and gh as usual and never ask about SSH or authentication. End with a short summary of the projects you added, excluded, or removed."
  log "Running Claude to update the project list, writing $report."
  status=0
  # Auto mode approves routine actions with a safety classifier, and denies, rather than prompts for, anything else.
  caffeinate -i "$claude_bin" -p "$prompt" --permission-mode auto --permission-prompts none --output-format json \
    > "$json" < /dev/null || status=$?
  jq -r '.result // empty' "$json" > "$report" 2>/dev/null || true
  cost="$(jq -r '.total_cost_usd // empty' "$json" 2>/dev/null || true)"
  log "Claude finished with status $status${cost:+, cost \$$cost}."
  (( status == 0 )) || fail "Claude exited with status $status." "$report"
  python3 -I scripts/profile.py --offline --check || fail "The project list still needs changes after Claude ran." "$report"
fi

# The banners draw the contribution graph and the star total listed in README.md, and its alt text repeats their label.
for theme in light dark; do
  python3 -I scripts/banner.py --theme "$theme" --out "assets/banner-$theme.svg" > /dev/null < /dev/null ||
    fail "scripts/banner.py failed."
done
label="$(sed -nE 's/.* aria-label="([^"]*)".*/\1/p' assets/banner-light.svg | head -1)"
[[ -n "$label" ]] || fail "Could not read the banner's label in $repo/assets/banner-light.svg."
LABEL="$label" perl -0pi -e 's/(<img alt=")[^"]*(" src="assets\/banner-light\.svg")/$1$ENV{LABEL}$2/' README.md
grep -qF "<img alt=\"$label\" src=\"assets/banner-light.svg\"" README.md ||
  fail "Could not update the banner's alt text in $repo/README.md."

if [[ -n "$(git status --porcelain -- . ':!README.md' ':!projects.json' ':!data' ':!assets')" ]]; then
  fail "Files other than README.md, projects.json, data, and assets changed in $repo; leaving them uncommitted."
fi
if [[ -z "$(git status --porcelain)" ]]; then
  log "The profile is up to date."
  exit 0
fi

git add -A README.md projects.json data assets
# The commit message lists the changed star and contributor counts and the projects added, removed, and excluded.
changes="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/update-profile-changes.py")" ||
  fail "update-profile-changes.py failed."
# The subject names the week's changes; the generic wording covers a change that has no counts or projects to name.
message="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/update-profile-changes.py" --subject)" ||
  fail "update-profile-changes.py --subject failed."
if [[ -z "$message" ]]; then
  if $claude; then
    message="Update projects, stars, and contributors."
  else
    message="Update stars and contributors."
  fi
fi
if [[ -n "$changes" ]]; then message+=$'\n\n'"$changes"; fi
if $claude; then message+=$'\n\n'"Co-Authored-By: Claude <noreply@anthropic.com>"; fi
printf '%s\n' "$message" | git commit -q -F - || fail "Could not commit in $repo."
git push -q origin master < /dev/null || fail "Could not push $repo; the commit is local."
log "Pushed $(git rev-parse --short HEAD) to dblock/dblock."
notify update-profile "Pushed $(git rev-parse --short HEAD) to dblock/dblock."
exit
}
