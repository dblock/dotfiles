#!/bin/bash
# Exclude the folders agents write to constantly from Spotlight indexing, which otherwise burns CPU under load.
set -euo pipefail

if ! command -v mdexclude >/dev/null 2>&1; then
  brew install mattt/tap/mdexclude
fi

for folder in "$HOME/source" "$HOME/.claude" "$HOME/Dropbox/Personal/DigitalOcean/mongo/backup"; do
  if mdexclude list | grep -qxF "$folder"; then
    echo "Already excluded: $folder."
  else
    mdexclude add "$folder"
  fi
done
