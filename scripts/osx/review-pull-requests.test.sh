#!/bin/bash
# Tests review-pull-requests.sh in a temporary home, with stubs in place of python3, osascript, and caffeinate.
# The sweep itself is tested by agents/skills/review-pull-requests/review.test.py.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/review-pull-requests.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home"

cat > "$tmp/bin/python3" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$STUB_ARGS"
[[ -f "$2" ]] || exit 9
[[ -z "${STUB_REPORT:-}" ]] || echo "$STUB_REPORT" > "${@: -1}"
[[ -z "${STUB_SUMMARY:-}" ]] || echo "$STUB_SUMMARY"
[[ -z "${STUB_ERROR:-}" ]] || echo "$STUB_ERROR" >&2
exit "${STUB_STATUS:-0}"
EOF
printf '#!/bin/bash\nprintf "%%s\\n" "$@" >> "$STUB_ALERTS"\n' > "$tmp/bin/osascript"
printf '#!/bin/bash\nshift\nexec "$@"\n' > "$tmp/bin/caffeinate"
chmod +x "$tmp"/bin/*

fail() { echo "FAIL: $1" >&2; cat "$tmp/out" "$tmp/alerts" >&2; exit 1; }

# Runs the script with the given stub settings and arguments, and checks its exit status.
run() {
  local expected="$1" actual=0; shift
  : > "$tmp/alerts"
  env HOME="$tmp/home" PATH="$tmp/bin:$PATH" STUB_ARGS="$tmp/args" STUB_ALERTS="$tmp/alerts" \
    "$@" > "$tmp/out" 2>&1 || actual=$?
  [[ "$actual" == "$expected" ]] || fail "expected status $expected, got $actual"
}

run 0 STUB_REPORT="Full report." STUB_SUMMARY="1 ready to approve" bash "$script" --dry-run --pr o/r#7
grep -q "1 ready to approve; report in .*-dry-run.md" "$tmp/alerts" || fail "no notification"
grep -qx -- "--dry-run" "$tmp/args" || fail "the dry run option was not passed on"
grep -qx "o/r#7" "$tmp/args" || fail "the pull request was not passed on"

run 0 STUB_REPORT="Full report." bash "$script"
[[ ! -s "$tmp/alerts" ]] || fail "notified when nothing changed"
grep -q "nothing changed" "$tmp/out" || fail "nothing in the log"

run 1 STUB_STATUS=1 STUB_REPORT="Full report." STUB_SUMMARY="1 failed" STUB_ERROR="Broken." bash "$script"
grep -q "Pull request review failed" "$tmp/alerts" || fail "no alert"
grep -qx "28800" "$tmp/alerts" || fail "the alert could last until the next run"
grep -q "Broken." "$tmp/out" || fail "the error is not in the log"

# A run that could not start has no report, so the alert opens the errors.
rm -f "$tmp/home/Library/Logs/review-pull-requests"/*.md
run 1 STUB_STATUS=1 STUB_ERROR="Offline." bash "$script"
grep -q "last-errors.txt" "$tmp/alerts" || fail "the alert does not open the errors"

# Only one sweep runs at a time.
echo $$ > "$tmp/home/Library/Logs/review-pull-requests/.lock"
run 1 bash "$script"
grep -q "Another sweep is running" "$tmp/out" || fail "ran next to another sweep"

echo "All review-pull-requests.sh tests passed."
