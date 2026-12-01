# Karabiner

[Karabiner-Elements](https://karabiner-elements.pqrs.org) remaps keys on macOS. Install it with `brew install --cask karabiner-elements`, then allow its background items in System Settings > General > Login Items & Extensions and add `/Applications/Karabiner-Elements.app/Contents/Helpers/Karabiner-Core-Service.app` to Privacy & Security > Input Monitoring. [setup.sh](../scripts/setup.sh) links this directory as `~/.config/karabiner`; Karabiner replaces [`karabiner.json`](karabiner.json) when it saves, so the directory is linked rather than the file, and its `automatic_backups` are ignored.

In Terminal, pressing Left or Right twice within 300 ms sends `ctrl+b` `b`, which toggles the [herdr](../herdr/README.md) sidebar. The first press still reaches the pane, and holding the key repeats normally. Karabiner reloads the file when it changes; check a rule with `/Applications/Karabiner-Elements.app/Contents/Helpers/karabiner_cli --lint-complex-modifications <rule.json>`.
