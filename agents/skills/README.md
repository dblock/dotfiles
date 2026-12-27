# Skills

Shared skills loaded by Claude Code and GitHub Copilot CLI; see [Agents](../README.md) for how they are linked.

| Skill | Purpose |
| --- | --- |
| [create-project](create-project/SKILL.md) | Create a Ruby gem, JavaScript package, or Rust crate from agreed scope through a stack of GitHub PRs, with ecosystem guides in [ruby.md](create-project/ruby.md), [javascript.md](create-project/javascript.md), and [rust.md](create-project/rust.md). |
| [explain-with-video](explain-with-video/SKILL.md) | Make a narrated explainer video of a repository or pull request; vendored from [marekkirejczyk/skills](https://github.com/marekkirejczyk/skills), see its [README](explain-with-video/README.md). |
| [git-twig](git-twig/SKILL.md) | Create linked Git worktrees with native copy-on-write through `git twig new`; vendored from [`leostera/git-twig`](https://github.com/leostera/git-twig) with `git twig skill`. |
| [github-images](github-images/SKILL.md) | Upload screenshots and other images to GitHub from the terminal and embed them in PR and issue descriptions and comments. |
| [gws](gws/SKILL.md) | Read Gmail and other Google Workspace data with the Google Workspace CLI, including OAuth setup. |
| [imessage](imessage/SKILL.md) | Search, read, and count iMessage and SMS history on macOS with `imsg`. |
| [improve-ci](improve-ci/SKILL.md) | Judge what pull requests wait on in active projects, or one named project, then open PRs that shorten GitHub Actions CI and compare the times before and after, using the changes in [playbook.md](improve-ci/playbook.md) and skipping the projects excluded in [projects.yml](improve-ci/projects.yml). |
| [modernize-project](modernize-project/SKILL.md) | Find stale maintained Ruby and JavaScript projects and modernize them in parallel as stacked PRs: GitHub Actions CI on current runtimes, documentation linting, faster CI, current Danger, and dependency updates through update-dependencies, with ecosystem guides in [ruby.md](modernize-project/ruby.md) and [javascript.md](modernize-project/javascript.md). |
| [newrelic-sweep](newrelic-sweep/SKILL.md) | Sweep New Relic for every DigitalOcean App Platform app for errors, performance, reliability, capacity, alerts, and monitoring gaps, triage the findings, propose a fix for each where feasible, and open PRs after checking for existing or closed ones, skipping apps excluded in the uncommitted `~/.config/newrelic/config.yml`. |
| [review-pull-requests](review-pull-requests/SKILL.md) | Review other people's pull requests in the projects listed in [projects.yml](review-pull-requests/projects.yml): allow CI for first-time contributors when nothing looks malicious, comment on problems, ask to squash or rebase, and recommend what to approve, without ever approving or merging. |
| [trusted-publishers](trusted-publishers/SKILL.md) | Configure or list RubyGems and crates.io trusted publishers through the registry APIs. |
| [update-dependencies](update-dependencies/SKILL.md) | Sweep active projects (writable repositories with recent activity, DigitalOcean-deployed apps, and an include list, minus an exclude list in [projects.yml](update-dependencies/projects.yml)), or one named project, from an up-to-date default branch: open a PR per project with minor and patch updates and major development and test dependency updates in every ecosystem, stack feasible major upgrades on top, and suggest the rest, with ecosystem guides in [ruby.md](update-dependencies/ruby.md), [javascript.md](update-dependencies/javascript.md), and [other.md](update-dependencies/other.md). |

Keep each `description` short, since every session loads all of them: say what the skill does and when to use it, and leave the procedure to the skill. Put ecosystem-specific detail in a guide next to `SKILL.md` that is read only when it applies.

To add a skill, create `<name>/SKILL.md` in this folder and run [scripts/setup.sh](../../scripts/setup.sh). Run `/skills reload` in Copilot CLI to load it; Claude Code picks it up in new sessions.
