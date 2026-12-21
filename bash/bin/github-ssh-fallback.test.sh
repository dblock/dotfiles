#!/bin/bash
# Tests github-ssh-fallback with fake ssh and gh commands. Usage: bash bash/bin/github-ssh-fallback.test.sh

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0

# fake <name> <exit status> <output>
fake() { printf '#!/bin/bash\n[[ -n "$FAKE_OUT_%s" ]] && echo "$FAKE_OUT_%s"\nexit "${FAKE_RC_%s:-0}"\n' "$1" "$1" "$1" > "$tmp/$1"; chmod +x "$tmp/$1"; }
fake ssh
fake gh

# run <ssh output> <gh status>: prints the git config count, the flag and the rewrite, or "none".
run() {
  FAKE_OUT_ssh="$1" FAKE_RC_ssh=1 FAKE_RC_gh="$2" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=a.b GIT_CONFIG_VALUE_0=c PATH="$tmp:$PATH" \
    bash -c 'source "$1" 2> /dev/null; echo "count=${GIT_CONFIG_COUNT:-} flag=${GITHUB_SSH_FALLBACK:-} prompt=${GIT_TERMINAL_PROMPT:-} k1=${GIT_CONFIG_KEY_1:-} v1=${GIT_CONFIG_VALUE_1:-} k0=${GIT_CONFIG_KEY_0:-}"' _ "$here/github-ssh-fallback"
}

check() {
  if [[ "$2" == "$3" ]]; then echo "ok: $1"; else echo "FAIL: $1"; echo "  expected: $3"; echo "  actual:   $2"; failures=$((failures + 1)); fi
}

check "SSH works, so nothing changes" "$(run 'Hi dblock! You'"'"'ve successfully authenticated, but GitHub does not provide shell access.' 0)" \
  "count=1 flag= prompt= k1= v1= k0=a.b"
check "SSH fails and gh is logged in, so git rewrites remotes and keeps existing settings" "$(run 'sign_and_send_pubkey: signing failed' 0)" \
  "count=5 flag=1 prompt=0 k1=url.https://github.com/.insteadOf v1=git@github.com: k0=a.b"
check "SSH fails and gh is logged out, so nothing changes" "$(run 'Permission denied (publickey).' 1)" \
  "count=1 flag= prompt= k1= v1= k0=a.b"

exit $((failures > 0))
