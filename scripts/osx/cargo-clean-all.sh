#!/bin/bash
# Cleans Cargo projects under ~/source that were not built in the last 7 days, Sundays at 3:00, from
# LaunchAgents/com.dblock.cargo-clean-all.plist.
#
# Usage: cargo-clean-all.sh

set -euo pipefail

# A named pipe that a test left behind makes cargo-clean-all wait forever, so delete those first. Newer ones may be in
# use, and cargo-clean-all does not clean their projects yet. See https://github.com/XAMPPRocky/remove_dir_all/issues/82.
find "$HOME/source" -type p -path '*/target/*' -mtime +1 -print -delete || echo "Some folders could not be searched." >&2

exec "$HOME/.cargo/bin/cargo-clean-all" --yes --keep-days 7 "$HOME/source"
