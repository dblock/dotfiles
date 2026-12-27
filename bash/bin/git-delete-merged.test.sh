#!/bin/bash
# Tests git-delete-merged on a temporary repository, with fake ssh and gh commands.
# Usage: bash bash/bin/git-delete-merged.test.sh

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
failures=0
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com

mkdir -p "$tmp/bin" "$tmp/prs" "$tmp/pushes" "$tmp/root"

# SSH authenticates but serves no repository, so fetches fail and the known state is used.
cat > "$tmp/bin/ssh" <<'FAKE'
#!/bin/bash
echo "You've successfully authenticated." >&2
exit 1
FAKE

# Answers from pushes/<number> and prs/<branch>, which has the state, head, number, and owner, acme by default, of a pull
# request; prs/<branch>.fail makes the lookup fail.
cat > "$tmp/bin/gh" <<FAKE
#!/bin/bash
case "\$1 \$2" in
  "pr list")
    while [[ "\$1" != --head ]]; do shift; done
    branch="\$2"
    while [[ "\$1" != --jq ]]; do shift; done
    [[ -e "$tmp/prs/\$branch.fail" ]] && exit 1
    [[ -e "$tmp/prs/\$branch" ]] || { echo '[]' | jq -r "\$2"; exit; }
    read -r state head number owner < "$tmp/prs/\$branch"
    jq -n --arg state "\$state" --arg head "\$head" --argjson number "\$number" --arg owner "\${owner:-acme}" \
      '[{state: \$state, headRefOid: \$head, number: \$number, headRepositoryOwner: {login: \$owner}}]' | jq -r "\$2"
    exit ;;
  "api user") echo me; exit 0 ;;
  "api graphql")
    for arg in "\$@"; do [[ "\$arg" == number=* ]] && cat "$tmp/pushes/\${arg#number=}" 2>/dev/null; done
    exit 0 ;;
esac
FAKE
chmod +x "$tmp/bin/ssh" "$tmp/bin/gh"

repo="$tmp/root/repo"
git init -q -b main "$repo"
git -C "$repo" remote add origin git@github.com:acme/repo.git
echo target > "$repo/.gitignore"
git -C "$repo" add .gitignore
git -C "$repo" commit -q -m Initial

# worktree <name>: adds a worktree on a new branch with one commit.
worktree() {
  git -C "$repo" worktree add -q -b "$1" "$tmp/$1" main 2>/dev/null
  echo "$1" > "$tmp/$1/$1"
  git -C "$tmp/$1" add "$1"
  git -C "$tmp/$1" commit -q -m "$1"
}

tip() { git -C "$repo" rev-parse "$1"; }

# age <name>: makes everything in a worktree, and its last checkout, 30 days old.
age() {
  local old
  old="$(date -v-30d +%Y%m%d%H%M 2>/dev/null || date -d '30 days ago' +%Y%m%d%H%M)"
  find "$tmp/$1" -exec touch -h -t "$old" {} +
  touch -t "$old" "$(git -C "$tmp/$1" rev-parse --path-format=absolute --git-path logs/HEAD)"
}

other=1111111111111111111111111111111111111111

worktree merged; echo "MERGED $(tip merged) 1" > "$tmp/prs/merged"
worktree replaced; echo "MERGED $other 2" > "$tmp/prs/replaced"; printf '%s\n' "$(tip replaced)" "$other" > "$tmp/pushes/2"
worktree from-fork; echo "MERGED $(tip from-fork) 7 me" > "$tmp/prs/from-fork"
worktree from-stranger; echo "MERGED $(tip from-stranger) 8 stranger" > "$tmp/prs/from-stranger"
worktree unpushed; echo "MERGED $other 3" > "$tmp/prs/unpushed"; echo "$(tip main)" > "$tmp/pushes/3"
worktree replaced-dirty; echo "MERGED $other 4" > "$tmp/prs/replaced-dirty"; tip replaced-dirty > "$tmp/pushes/4"
echo change > "$tmp/replaced-dirty/new"
worktree open; echo "OPEN $(tip open) 5" > "$tmp/prs/open"; age open
worktree closed; echo "CLOSED $(tip closed) 6" > "$tmp/prs/closed"; age closed
worktree idle; age idle
worktree idle-dirty; echo change > "$tmp/idle-dirty/new"; age idle-dirty
worktree active
worktree built; mkdir "$tmp/built/target"; age built; touch "$tmp/built/target/output"
worktree unknown; touch "$tmp/prs/unknown.fail"; age unknown
git -C "$repo" worktree add -q --detach "$tmp/detached" main 2>/dev/null; age detached
git -C "$repo" worktree add -q --detach "$tmp/detached-active" main 2>/dev/null

run() { PATH="$tmp/bin:$PATH" bash "$here/git-delete-merged" --local-only "$@" "$tmp/root" 2>&1; }

pass() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }
has() { if [[ "$output" == *"$2"* ]]; then pass "$1"; else fail "$1"; fi; }
lacks() { if [[ "$output" != *"$2"* ]]; then pass "$1"; else fail "$1"; fi; }
gone() { if [[ ! -e "$tmp/$1" ]] && ! git -C "$repo" show-ref -q "refs/heads/$1"; then pass "$1 is deleted"; else fail "$1 is deleted"; fi; }
kept() { if [[ -e "$tmp/$1/.git" ]]; then pass "$1 is kept"; else fail "$1 is kept"; fi; }

output="$(run --dry-run)"
has "a dry run says what it would delete" "Removing worktree $tmp/replaced."
kept merged
kept replaced

replaced_tip="$(tip replaced)"
output="$(run)"
status=$?
if [[ "$status" -eq 0 ]]; then pass "the run succeeds"; else fail "the run succeeds"; fi
gone merged
gone replaced
gone from-fork
has "the log has the deleted commit and pull request" "replaced at ${replaced_tip:0:12}, merged in acme/repo#2."
for name in from-stranger unpushed replaced-dirty open closed idle idle-dirty active built unknown detached detached-active; do kept "$name"; done
has "a commit that was never pushed keeps its branch" "unpushed: it has commits that are not in the merged acme/repo pull request."
has "an idle worktree without a pull request is listed" "$tmp/idle is on idle, which has no pull request."
has "an idle worktree with changes says so" "$tmp/idle-dirty is on idle-dirty, which has no pull request. It has uncommitted changes."
has "an idle worktree with a closed pull request is listed" "$tmp/closed is on closed, whose pull request was closed without merging."
has "an idle worktree without a branch is listed" "$tmp/detached has no branch checked out."
for name in open active built unknown detached-active; do lacks "$name is not listed" "$tmp/$name "; done
has "the summary counts idle worktrees" "Deleted 3 branches, skipped 1, failed 0, listed 4 idle worktrees."

[[ "$failures" -eq 0 ]] || echo "$output"
exit $((failures > 0))
