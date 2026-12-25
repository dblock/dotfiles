#!/bin/bash
# Tests improve-ci.sh in a temporary home, with stubs in place of claude, ssh, osascript, and caffeinate.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/improve-ci.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home/source"
logs="$tmp/home/Library/Logs/improve-ci"
report="$logs/$(date +%F).md"

cat > "$tmp/bin/claude" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$STUB_ARGS"
[[ -z "${STUB_HISTORY:-}" ]] || printf "$STUB_HISTORY" >> "$STUB_LOGS/history.tsv"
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

run 0 STUB_HISTORY='2026-01-03\ta/b\timproved\n2026-01-03\ta/c\tblocked\n' STUB_REPORT="Full report." bash "$script"
grep -q "1 improved, 0 not faster, 0 left alone, 0 need you, 0 failed, 1 blocked" "$tmp/out" || fail "wrong counts"
grep -q "Full report." "$report" || fail "the report was replaced by the last message"
grep -q "Sweep finished" "$tmp/alerts" || fail "no notification"
grep -q "history.tsv" "$tmp/args" || fail "the prompt does not name the history"

# Claude exits 0 without doing anything; results of earlier runs don't count.
run 1 bash "$script"
grep -q "completed no projects" "$tmp/alerts" || fail "no alert for an empty sweep"
grep -q "Last message." "$report" || fail "no fallback to the last message"

run 1 STUB_HISTORY='2026-01-10\ta/b\tblocked\n' bash "$script"
run 0 STUB_HISTORY='2026-01-17\ta/b\tleave alone\n' bash "$script"
run 3 STUB_STATUS=3 STUB_HISTORY='2026-01-24\ta/b\tneeds you\n' bash "$script"
grep -q "exited with status 3" "$tmp/alerts" || fail "no alert for a failed run"

# A dry run sweeps nothing, so it needs no results.
run 0 bash "$script" --dry-run
[[ "$(wc -l < "$logs/history.tsv")" -eq 5 ]] || fail "the history was changed"

echo "All improve-ci.sh tests passed."
