#!/bin/bash
# Tests checkout.sh on repositories in a temporary home.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/checkout.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com
unset SWEEP_CHECKOUTS_DIR
leftovers="$HOME/Library/Logs/update-dependencies/leftovers/$(date +%F)"

fail() { echo "FAIL: $1" >&2; cat "$tmp/out" >&2; exit 1; }

# Runs the script with the given arguments and checks its exit status.
run() {
  local expected="$1" actual=0; shift
  bash "$script" "$@" > "$tmp/out" 2>&1 || actual=$?
  [[ "$actual" == "$expected" ]] || fail "expected status $expected, got $actual"
}

# Creates a repository with one commit on main.
repo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
  echo one > "$1/Gemfile.lock"
  echo ignored > "$1/.gitignore"
  git -C "$1" add Gemfile.lock .gitignore
  git -C "$1" commit -q -m Initial
}

branch() { git -C "$1" branch --show-current; }
dirty() { git -C "$1" status --porcelain; }

# Unfinished work, staged, unstaged, and untracked, is saved and discarded; commits, stashes, and ignored files stay.
a="$HOME/source/group/a"
repo "$a"
echo stashed > "$a/Gemfile.lock"; git -C "$a" stash -q
run 0 start "$a" main
git -C "$a" switch -q -c dblock/update-dependencies
echo two > "$a/Gemfile.lock"; git -C "$a" commit -q -am Update
echo three > "$a/Gemfile.lock"
echo staged > "$a/staged"; git -C "$a" add staged
mkdir "$a/new dir"; printf 'a\0b' > "$a/new dir/dump.rdb"
echo keep > "$a/ignored"
run 0 finish "$a"
[[ "$(branch "$a")" == main && -z "$(dirty "$a")" ]] || fail "the checkout was not returned"
[[ -f "$a/ignored" ]] || fail "an ignored file was deleted"
[[ "$(git -C "$a" stash list | wc -l)" -eq 1 ]] || fail "the stash was changed"
grep -q "$leftovers/group-a.patch" "$tmp/out" || fail "the patch is not named"
git -C "$a" switch -q dblock/update-dependencies
[[ "$(cat "$a/Gemfile.lock")" == two ]] || fail "the commit was lost"
git -C "$a" apply "$leftovers/group-a.patch"
[[ "$(cat "$a/Gemfile.lock")" == three && -f "$a/staged" && -f "$a/new dir/dump.rdb" ]] || fail "the patch is incomplete"

# A checkout that is dirty at the start is refused, and never touched.
run 1 start "$a" main
run 1 finish "$a"
[[ "$(cat "$a/Gemfile.lock")" == three ]] || fail "existing changes were discarded"

# A clean checkout is returned without a patch, and only once.
b="$HOME/source/b"
repo "$b"
run 0 start "$b" main
git -C "$b" switch -q -c dblock/upgrade-faraday-3
run 0 finish "$b"
[[ "$(branch "$b")" == main && ! -e "$leftovers/b.patch" ]] || fail "the clean checkout was not returned"
echo mine > "$b/Gemfile.lock"
run 1 finish "$b"
[[ "$(cat "$b/Gemfile.lock")" == mine ]] || fail "changes made after the sweep were discarded"
git -C "$b" restore .

# Someone else's branch and a detached HEAD are left alone.
run 0 start "$b" main
git -C "$b" switch -q -c dblock/my-work; echo mine > "$b/Gemfile.lock"
run 1 finish "$b"
[[ "$(branch "$b")" == dblock/my-work && "$(cat "$b/Gemfile.lock")" == mine ]] || fail "another branch was changed"
git -C "$b" restore .; git -C "$b" switch -q main
run 0 start "$b" main
git -C "$b" switch -q --detach; echo mine > "$b/Gemfile.lock"
run 1 finish "$b"
[[ "$(cat "$b/Gemfile.lock")" == mine ]] || fail "a detached HEAD was changed"
git -C "$b" restore .; git -C "$b" switch -q main

# --all finishes the rest after a failure, a second patch doesn't replace the first, and other runs are not touched.
c="$HOME/source/c"
repo "$c"
git -C "$a" reset -q --hard; git -C "$a" clean -fdq; git -C "$a" switch -q main
run 0 start "$c" main
echo other > "$c/Gemfile.lock"
export SWEEP_CHECKOUTS_DIR="$tmp/run"
run 0 start "$a" main
run 0 start "$b" main
echo four > "$a/Gemfile.lock"
git -C "$b" switch -q dblock/my-work
run 1 finish --all
[[ -z "$(dirty "$a")" && -f "$leftovers/group-a-2.patch" ]] || fail "--all did not return the checkout"
[[ "$(cat "$c/Gemfile.lock")" == other ]] || fail "--all touched another run's checkout"
run 0 finish --all

run 2
run 2 start "$a"
echo "All checkout.sh tests passed."
