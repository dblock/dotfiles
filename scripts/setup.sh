#!/bin/bash
DOTFILES_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"

echo "Setting up from $DOTFILES_DIR ..."

[[ ! -s "$HOME/.bash_aliases" ]] && ln -s "$DOTFILES_DIR/bash/.bash_aliases" "$HOME/.bash_aliases"
[[ ! -s "$HOME/.bash_profile" ]] && ln -s "$DOTFILES_DIR/bash/.bash_profile" "$HOME/.bash_profile"
[[ ! -s "$HOME/.git-prompt.sh" ]] && ln -s "$DOTFILES_DIR/bash/.git-prompt.sh" "$HOME/.git-prompt.sh"
[[ ! -s "$HOME/.git-completion.sh" ]] && ln -s "$DOTFILES_DIR/bash/.git-completion.sh" "$HOME/.git-completion.sh"
[[ ! -s "$HOME/.bin" ]] && ln -s "$DOTFILES_DIR/bash/bin" "$HOME/.bin"
[[ ! -s "$HOME/.jsbeautifyrc" ]] && ln -s "$DOTFILES_DIR/bash/.jsbeautifyrc" "$HOME/.jsbeautifyrc"
[[ ! -s "$HOME/.inputrc" ]] && ln -s "$DOTFILES_DIR/bash/.inputrc" "$HOME/.inputrc"

# Lint Markdown before every commit that changes it.
git -C "$DOTFILES_DIR" config core.hooksPath .githooks

# Link $2 to $1. Re-point links that already point into this repository (so moved files are
# picked up); leave any other existing file or link alone.
link_agent_file() {
  local target="$1" link="$2"
  mkdir -p "$(dirname "$link")"
  if [[ -L "$link" && "$(readlink "$link")" == "$DOTFILES_DIR"/* ]]; then
    ln -sfn "$target" "$link"
  elif [[ -e "$link" || -L "$link" ]]; then
    echo "Skipping $link: it exists and does not point into $DOTFILES_DIR."
  else
    ln -s "$target" "$link"
  fi
}

# Agent instructions: shared instructions plus per-tool overrides (see agents/README.md).
link_agent_file "$DOTFILES_DIR/agents/instructions.md" "$HOME/.copilot/copilot-instructions.md"
link_agent_file "$DOTFILES_DIR/agents/copilot/copilot.instructions.md" "$HOME/.copilot/instructions/copilot.instructions.md"
link_agent_file "$DOTFILES_DIR/agents/claude/CLAUDE.md" "$HOME/.claude/CLAUDE.md"
link_agent_file "$DOTFILES_DIR/agents/claude/settings.json" "$HOME/.claude/settings.json"
link_agent_file "$DOTFILES_DIR/agents/claude/hooks" "$HOME/.claude/hooks"

# Copilot CLI session tools, used by the agent-baby-names plugin to name new sessions.
if command -v copilot >/dev/null 2>&1; then
  copilot_settings="${COPILOT_HOME:-$HOME/.copilot}/settings.json"
  mkdir -p "$(dirname "$copilot_settings")"
  [[ -f "$copilot_settings" ]] || printf '{}\n' >"$copilot_settings"
  copilot_settings_tmp="$(mktemp "$copilot_settings.XXXXXX")"
  if jq '.sessionManagementTools = ((.sessionManagementTools // {}) + {scope: "in-process", enabled: true})' \
    "$copilot_settings" >"$copilot_settings_tmp"; then
    mv "$copilot_settings_tmp" "$copilot_settings"
  else
    rm -f "$copilot_settings_tmp"
    exit 1
  fi
fi

# herdr, the terminal workspace the agents run in: its configuration, and its integrations reporting Claude Code and
# Copilot CLI sessions to it, which keep their herdr-managed hook scripts current.
link_agent_file "$DOTFILES_DIR/herdr/config.toml" "$HOME/.config/herdr/config.toml"
if command -v herdr >/dev/null 2>&1; then
  herdr integration install claude >/dev/null
  herdr integration install copilot >/dev/null
fi

# Karabiner-Elements key remapping (see karabiner/README.md). Link the directory, since Karabiner replaces
# karabiner.json when it saves.
link_agent_file "$DOTFILES_DIR/karabiner" "$HOME/.config/karabiner"

# Shared skills, linked into both tools.
for skill_dir in "$DOTFILES_DIR"/agents/skills/*; do
  [[ -f "$skill_dir/SKILL.md" ]] || continue
  link_agent_file "$skill_dir" "$HOME/.copilot/skills/$(basename "$skill_dir")"
  link_agent_file "$skill_dir" "$HOME/.claude/skills/$(basename "$skill_dir")"
done

# Project lists for the skills that sweep projects.
link_agent_file "$DOTFILES_DIR/agents/skills/update-dependencies/projects.yml" "$HOME/.config/update-dependencies/projects.yml"
link_agent_file "$DOTFILES_DIR/agents/skills/improve-ci/projects.yml" "$HOME/.config/improve-ci/projects.yml"
link_agent_file "$DOTFILES_DIR/agents/skills/review-pull-requests/projects.yml" "$HOME/.config/review-pull-requests/projects.yml"

if [[ "$(uname)" == "Darwin" ]]; then
  mkdir -p "$HOME/Library/LaunchAgents"
  for agent in "$DOTFILES_DIR"/scripts/osx/LaunchAgents/*.plist; do
    [[ -f "$agent" ]] || continue
    agent_link="$HOME/Library/LaunchAgents/$(basename "$agent")"
    [[ -e "$agent_link" || -L "$agent_link" ]] || ln -s "$agent" "$agent_link"
  done
fi

if ! grep -q "$DOTFILES_DIR/bash/.bashrc" "$HOME/.bashrc"; then
  echo "Appending to $HOME/.bashrc ..."
  echo "source \"$DOTFILES_DIR/bash/.bashrc\"" >> "$HOME/.bashrc"
fi

echo "Done."
