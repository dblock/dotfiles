#!/bin/bash
# Tests update-dependencies.sh in a temporary home, with stubs in place of claude, ssh, osascript, and caffeinate.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/update-dependencies.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home/source"
logs="$tmp/home/Library/Logs/update-dependencies"
report="$logs/$(date +%F).md"

cat > "$tmp/bin/claude" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$STUB_ARGS"
[[ -z "${STUB_HISTORY:-}" ]] || printf "$STUB_HISTORY" >> "$STUB_LOGS/history.tsv"
[[ -z "${STUB_DIRTY:-}" ]] || printf "$STUB_DIRTY" >> "$STUB_LOGS/dirty.tsv"
if [[ -n "${STUB_CHECKOUT:-}" ]]; then
  "$STUB_CHECKOUT_SCRIPT" start "$STUB_CHECKOUT" main > /dev/null
  git -C "$STUB_CHECKOUT" switch -q -c dblock/update-dependencies
  echo unfinished > "$STUB_CHECKOUT/Gemfile.lock"
fi
[[ -z "${STUB_REPORT:-}" ]] || echo "$STUB_REPORT" > "$STUB_LOGS/$(date +%F).md"
echo '{"result":"Last message.","total_cost_usd":1.5}'
exit "${STUB_STATUS:-0}"
EOF
printf '#!/bin/bash\necho "You have successfully authenticated"\n' > "$tmp/bin/ssh"
printf '#!/bin/bash\nprintf "%%s\\n" "$@" >> "$STUB_ALERTS"\n' > "$tmp/bin/osascript"
printf '#!/bin/bash\nshift\nexec "$@"\n' > "$tmp/bin/caffeinate"
chmod +x "$tmp"/bin/*

fail() { echo "FAIL: $1" >&2; cat "$tmp/out" >&2; exit 1; }

# Runs the script with the given stub settings and arguments, and checks its exit status.
run() {
  local expected="$1" actual=0; shift
  : > "$tmp/alerts"
  env HOME="$tmp/home" PATH="$tmp/bin:$PATH" STUB_ARGS="$tmp/args" STUB_ALERTS="$tmp/alerts" STUB_LOGS="$logs" \
    "$@" > "$tmp/out" 2>&1 || actual=$?
  [[ "$actual" == "$expected" ]] || fail "expected status $expected, got $actual"
}

run 0 STUB_HISTORY='2026-01-03\ta/b\tupdated\n2026-01-03\ta/c\tblocked\n' STUB_REPORT="Full report." bash "$script"
grep -q "1 updated, 0 current, 0 failed, 1 blocked" "$tmp/out" || fail "wrong counts"
grep -q "Full report." "$report" || fail "the report was replaced by the last message"
grep -q "Sweep finished" "$tmp/alerts" || fail "no notification"
grep -q "history.tsv" "$tmp/args" || fail "the prompt does not name the history"

# Claude exits 0 without doing anything; results of earlier runs don't count.
run 1 bash "$script"
grep -q "completed no projects" "$tmp/alerts" || fail "no alert for an empty sweep"
grep -q "Last message." "$report" || fail "no fallback to the last message"

run 1 STUB_HISTORY='2026-01-10\ta/b\tblocked\n' bash "$script"
run 0 STUB_HISTORY='2026-01-17\ta/b\tcurrent\n' bash "$script"
run 3 STUB_STATUS=3 STUB_HISTORY='2026-01-24\ta/b\tupdated\n' bash "$script"
grep -q "exited with status 3" "$tmp/alerts" || fail "no alert for a failed run"

# A dry run sweeps nothing, so it needs no results.
run 0 bash "$script" --dry-run
[[ "$(wc -l < "$logs/history.tsv")" -eq 5 ]] || fail "the history was changed"

# A sweep that stops partway has its checkouts returned, with the unfinished work in a patch.
repo="$tmp/home/source/project"
git init -q -b main "$repo"
echo original > "$repo/Gemfile.lock"
git -C "$repo" add Gemfile.lock
git -C "$repo" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m Initial
run 3 STUB_STATUS=3 STUB_CHECKOUT="$repo" \
  STUB_CHECKOUT_SCRIPT="$(dirname "$script")/../../agents/skills/update-dependencies/checkout.sh" bash "$script"
[[ "$(git -C "$repo" branch --show-current)" == main && "$(cat "$repo/Gemfile.lock")" == original ]] ||
  fail "the checkout was not returned"
grep -q unfinished "$logs/leftovers/$(date +%F)/project.patch" || fail "the unfinished work was not saved"
grep -q "Checkouts the Sweep Left Behind" "$report" || fail "the report does not mention the returned checkout"

# Projects skipped in the previous sweep too are stuck; those skipped only now, or only in an older sweep, are not.
today="$(date +%F)"
printf '2026-01-17\ta/old\n2026-01-24\ta/stuck\n' > "$logs/dirty.tsv"
run 0 STUB_HISTORY="$today\ta/b\tupdated\n" STUB_DIRTY="$today\ta/old\n$today\ta/stuck\n$today\ta/new\n" \
  STUB_REPORT="Full report." bash "$script"
grep -q "0 blocked, 1 stuck" "$tmp/out" || fail "wrong stuck count"
grep -q "^- a/stuck$" "$report" || fail "the stuck project is not in the report"
! grep -qE "^- a/(old|new)$" "$report" || fail "a project that is not stuck is in the report"

# Without a directory for its records, the sweep doesn't start, whether mktemp fails or prints nothing.
for result in 0 1; do
  printf '#!/bin/bash\nexit %s\n' "$result" > "$tmp/bin/mktemp"
  chmod +x "$tmp/bin/mktemp"
  rm -f "$tmp/args"
  run 1 bash "$script"
  grep -q "did not start" "$tmp/alerts" || fail "no alert without a directory for the records"
  [[ ! -e "$tmp/args" ]] || fail "the sweep started without a directory for its records"
done
rm "$tmp/bin/mktemp"

echo "All update-dependencies.sh tests passed."
