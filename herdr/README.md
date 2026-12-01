<!-- eslint-disable-next-line markdown-preferences/heading-casing -- herdr spells its name in lowercase. -->
# herdr

[herdr](https://herdr.dev) is the terminal workspace manager the coding agents run in. Install it with `brew install herdr` before running [setup.sh](../scripts/setup.sh), which links [config.toml](config.toml) as `~/.config/herdr/config.toml` and runs `herdr integration install claude` and `herdr integration install copilot`.

The integrations report each Claude Code and Copilot CLI session to the herdr pane it runs in. The Claude Code one writes through the linked `~/.claude` into this repository, as [herdr-agent-state.sh](../agents/claude/hooks/herdr-agent-state.sh) and its `SessionStart` entry in [settings.json](../agents/claude/settings.json); commit what a herdr update changes there. The Copilot CLI one stays in `~/.copilot`, outside this repository. Check both with `herdr integration status`.

After changing [config.toml](config.toml), apply it to the running server with `herdr server reload-config`.
