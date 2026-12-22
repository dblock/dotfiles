#!/bin/bash
# Labels the herdr pane with the agent name and its path, which window_title in herdr/config.toml shows as {pane}.
[ -n "${HERDR_PANE_ID:-}" ] || exit 0

input=$(cat)
herdr="${HERDR_BIN_PATH:-herdr}"

if [ "$(jq -r '.hook_event_name // empty' <<<"$input")" = "SessionEnd" ]; then
  "$herdr" pane rename "$HERDR_PANE_ID" --clear >/dev/null 2>&1
  exit 0
fi

dir=$(jq -r '.cwd // empty' <<<"$input")
dir=${dir:-$PWD}
case "$dir" in
  "$HOME" | "$HOME"/*) dir="~${dir#"$HOME"}" ;;
esac
"$herdr" pane rename "$HERDR_PANE_ID" "Claude · $dir" >/dev/null 2>&1
exit 0
