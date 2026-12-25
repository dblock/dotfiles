# Agents

Instructions and skills shared by Claude Code and GitHub Copilot CLI. Each tool loads the same shared instructions and skills, plus a small file of its own overrides.

| File | Purpose | Linked as |
| --- | --- | --- |
| [instructions.md](instructions.md) | Shared development instructions. | `~/.copilot/copilot-instructions.md`; imported by `CLAUDE.md` |
| [claude/CLAUDE.md](claude/CLAUDE.md) | Imports the shared instructions and adds Claude Code overrides. | `~/.claude/CLAUDE.md` |
| [claude/settings.json](claude/settings.json) | Claude Code settings. | `~/.claude/settings.json` |
| [claude/hooks](claude/hooks/README.md) | Claude Code hooks, one folder each, registered in the settings. | `~/.claude/hooks` |
| [copilot/copilot.instructions.md](copilot/copilot.instructions.md) | Copilot CLI overrides, loaded after the shared instructions. | `~/.copilot/instructions/copilot.instructions.md` |
| [skills](skills/README.md) | Shared skills. | `~/.claude/skills/<name>` and `~/.copilot/skills/<name>` |
| [skills/improve-ci/projects.yml](skills/improve-ci/projects.yml) | Public include and exclude lists for improve-ci; private entries go in an untracked `projects.local.yml` next to the link. | `~/.config/improve-ci/projects.yml` |
| [skills/update-dependencies/projects.yml](skills/update-dependencies/projects.yml) | Public include and exclude lists for update-dependencies; private entries go in an untracked `projects.local.yml` next to the link. | `~/.config/update-dependencies/projects.yml` |

Keep `instructions.md` tool-neutral and put tool-specific behavior, such as co-author trailers, in the tool's overrides file. It is loaded into every session, so keep it to rules that apply to most work, and put procedures for a particular tool or task in a skill, which loads only when needed, leaving a one-line pointer to it in the instructions. The shared file is not named `AGENTS.md`, because Copilot CLI loads `AGENTS.md` files under the working directory as repository instructions and would load it twice while working in this repository.

## Hooks

See [Hooks](claude/hooks/README.md) for how to add a Claude Code hook.

## Session Names

Both tools name new sessions with the [agent-baby-names](https://github.com/dblock/agent-baby-names) plugin. Its Copilot CLI hook asks the agent to call `rename_session`, so setup enables the session tools when Copilot CLI is installed, limiting session access to the current Copilot process. To enable them without running setup, use:

```sh
copilot config sessionManagementTools.scope in-process
copilot config sessionManagementTools.enabled on
```

## Skills

See [Skills](skills/README.md) for the shared skills and how to add one.

## Research Sources

The shared instructions use [research-sources](https://github.com/SamuelZ12/research-sources) (`rsrc`) for social and forum research. It is installed separately, not vendored:

- Install it with `uv tool install git+https://github.com/SamuelZ12/research-sources`, its YouTube dependencies with `brew install yt-dlp deno`, and its skill with `npx skills add SamuelZ12/research-sources --global --agent claude-code github-copilot --yes`.
- For X and Reddit search, install the [Ego Lite](https://lite.ego.app/) browser from `https://cdn.ego.app/setup/macos/arm64/egolite.dmg` (`x64` for Intel), verify it with `spctl -a -vv` before copying it to `/Applications`, and finish its onboarding, which puts `ego-browser` on the `PATH`. Sign in to X and Reddit there.
- Make Ego Lite the X search backend with `RSRC_X_SEARCH=x-browser` in `~/.config/rsrc/x.env`, created with `install -m 600 /dev/null ~/.config/rsrc/x.env`.
- Verify with `rsrc check` and `rsrc check --live-x --live-reddit`.

## Setup

[scripts/setup.sh](../scripts/setup.sh) creates the links above. It re-points links that already point into this repository, so moved files are picked up, and leaves other existing files alone. Check what each tool loads with `copilot instruction list` and `/memory` in Claude Code.
