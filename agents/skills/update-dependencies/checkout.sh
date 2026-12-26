#!/bin/bash
# Returns the checkouts that a sweep used to their base branches, saving unfinished work as a patch. It only touches
# checkouts that were clean when the sweep started on them.
#
# Usage: checkout.sh start <path> <base branch>
#          Records a clean checkout before the sweep changes it. Fails when it has uncommitted or untracked changes.
#        checkout.sh finish <path>
#          Saves uncommitted and untracked changes as a patch, discards them, and switches to the base branch. Local
#          branches and stashes are kept. Fails, changing nothing, when it can't tell that the changes are the sweep's.
#        checkout.sh finish --all
#          Finishes every checkout that was started and not finished.
#
# Records are kept in SWEEP_CHECKOUTS_DIR, which a scheduled run sets to a directory of its own, so that it never
# finishes the checkouts of another run.
set -euo pipefail

log_dir="$HOME/Library/Logs/update-dependencies"
records="${SWEEP_CHECKOUTS_DIR:-$log_dir/checkouts}"

fail() { echo "$1" >&2; exit 1; }

# Prints the top directory of a checkout.
top_of() { git -C "$1" rev-parse --show-toplevel 2>/dev/null || fail "$1 is not a Git checkout."; }

# Prints a file name for a checkout, such as slack-slack-moji for ~/source/slack/slack-moji.
name_of() {
  local name="${1#"$HOME"/}"
  name="${name#source/}"
  name="${name#/}"
  echo "${name//\//-}"
}

start() {
  local path base="$2"
  path="$(top_of "$1")"
  [[ -z "$(git -C "$path" status --porcelain)" ]] || fail "$path has uncommitted or untracked changes."
  mkdir -p "$records"
  printf '%s\n%s\n' "$path" "$base" > "$records/$(name_of "$path")"
  echo "Started $path."
}

# Saves everything that is not committed, including untracked files, as one patch, and prints its path. It uses a copy of
# the index, so the checkout doesn't change.
save_patch() {
  local path="$1" dir patch index n=2
  dir="$log_dir/leftovers/$(date +%F)"
  patch="$dir/$(name_of "$path").patch"
  mkdir -p "$dir"
  while [[ -e "$patch" ]]; do patch="$dir/$(name_of "$path")-$n.patch"; n=$((n + 1)); done
  index="$(mktemp)"
  cp "$(git -C "$path" rev-parse --absolute-git-dir)/index" "$index"
  if GIT_INDEX_FILE="$index" git -C "$path" add -A 2>/dev/null &&
    GIT_INDEX_FILE="$index" git -C "$path" diff --cached --binary --no-color --no-ext-diff --no-textconv HEAD > "$patch" &&
    [[ -s "$patch" ]] && git -C "$path" apply -R --check "$patch" 2>/dev/null; then
    rm -f "$index"
    echo "$patch"
  else
    rm -f "$index" "$patch"
    return 1
  fi
}

finish() {
  local path base branch record patch=""
  path="$(top_of "$1")"
  record="$records/$(name_of "$path")"
  [[ -f "$record" ]] || fail "$path was not started by this sweep, or is already finished."
  base="$(sed -n 2p "$record")"
  # Whatever happens next, a later run must not take changes made after this one for the sweep's.
  rm -f "$record"
  branch="$(git -C "$path" branch --show-current)"
  case "$branch" in
    "$base" | dblock/update-dependencies* | dblock/upgrade-*) ;;
    *) fail "Left $path alone, because it is on ${branch:-no branch}, which is not a branch of the sweep." ;;
  esac
  if [[ -n "$(git -C "$path" status --porcelain)" ]]; then
    patch="$(save_patch "$path")" || fail "Left $path alone, because its changes could not be saved."
    git -C "$path" reset -q --hard HEAD
    git -C "$path" clean -fdq
    [[ -z "$(git -C "$path" status --porcelain)" ]] || fail "$path still has changes; a patch is in $patch."
  fi
  git -C "$path" switch -q "$base" || fail "$path is clean, but could not switch from $branch to $base."
  echo "Returned $path from $branch to $base.${patch:+ Its unfinished changes are in $patch.}"
}

finish_all() {
  local record result=0
  for record in "$records"/*; do
    [[ -f "$record" ]] || continue
    # In its own process, so that one failure doesn't stop the others.
    "$BASH" "$0" finish "$(sed -n 1p "$record")" || result=1
  done
  return "$result"
}

case "${1:-} $#" in
  "start 3") start "$2" "$3" ;;
  "finish 2") if [[ "$2" == --all ]]; then finish_all; else finish "$2"; fi ;;
  *) echo "Usage: checkout.sh start <path> <base branch> | finish <path> | finish --all." >&2; exit 2 ;;
esac
