# macOS

Setup scripts for macOS, run after [setup.sh](../setup.sh).

## Scheduled Jobs

[schedule.sh](schedule.sh) installs the tools the jobs need with Homebrew (`jq`, `doctl`, `mongosh`, and `mongodb-database-tools`), links and loads every LaunchAgent in [LaunchAgents](LaunchAgents) and schedules a daily 4:55 wake with `sudo pmset repeat`, so jobs run while the Mac would otherwise sleep; launchd runs a job missed during sleep when the Mac wakes, so the wake also starts a Saturday sweep the Mac slept through. macOS keeps only one repeating wake schedule, so it replaces any other. Rerun it after adding or changing a LaunchAgent, or on a new Mac.

| LaunchAgent | Schedule | Log |
| --- | --- | --- |
| [com.dblock.claude-remote-control](LaunchAgents/com.dblock.claude-remote-control.plist) | Always, from login, running `claude remote-control` in `~/source` so new Claude Code sessions can be started there from the Claude mobile app or claude.ai/code, in bypass permissions mode; launchd restarts it if it exits, such as after about 10 minutes offline, and it reconnects when the Mac wakes. | `~/Library/Logs/claude-remote-control.log` |
| [com.dblock.cargo-clean-all](LaunchAgents/com.dblock.cargo-clean-all.plist) | Sundays at 3:00, running [cargo-clean-all.sh](cargo-clean-all.sh) to clean Cargo projects under `~/source` that were not built in the last 7 days, after deleting leftover named pipes, which would make it hang. | `~/Library/Logs/cargo-clean-all.log` |
| [com.dblock.git-delete-merged](LaunchAgents/com.dblock.git-delete-merged.plist) | Sundays at 3:30, running [git-delete-merged](../../bash/bin/git-delete-merged) `--local-only` to delete local branches of every checkout under `~/source` whose GitHub pull request merged, with their clean worktrees, leaving remote branches alone. It also lists worktrees idle for 14 days that have no open or merged pull request, with their sizes, and keeps them. | `~/Library/Logs/git-delete-merged.log` |
| [com.dblock.git-sync-forks](LaunchAgents/com.dblock.git-sync-forks.plist) | Sundays at 4:00, running [git-sync-forks](../../bash/bin/git-sync-forks) to fast-forward the default branch of every checkout under `~/source` to its upstream, or origin, skipping branches with commits of their own and dirty worktrees; it pushes to forks only when run with `--push`, which the schedule leaves out because pushes run the forks' CI. | `~/Library/Logs/git-sync-forks.log` |
| [com.dblock.update-profile](LaunchAgents/com.dblock.update-profile.plist) | Sundays at 4:30, running [update-profile.sh](update-profile.sh) to refresh the [GitHub profile README](https://github.com/dblock/dblock) in `~/source/dblock/master` and push it; see [Update Profile](#update-profile). | `~/Library/Logs/update-profile.log` |
| [com.dblock.mongodb-backup](LaunchAgents/com.dblock.mongodb-backup.plist) | Daily at 5:00, running [mongodb-backup](../../bash/bin/mongodb-backup) to back up MongoDB clusters to Dropbox, keeping 30 daily and all monthly snapshots. | `~/Library/Logs/mongodb-backup.log` |
| [com.dblock.update-dependencies](LaunchAgents/com.dblock.update-dependencies.plist) | Every Saturday at 3:00, running [update-dependencies.sh](update-dependencies.sh); see [Update Dependencies](#update-dependencies). | `~/Library/Logs/update-dependencies.log` |
| [com.dblock.improve-ci](LaunchAgents/com.dblock.improve-ci.plist) | Every Sunday at 5:30, running [improve-ci.sh](improve-ci.sh); see [Improve CI](#improve-ci). | `~/Library/Logs/improve-ci.log` |
| [com.dblock.review-pull-requests](LaunchAgents/com.dblock.review-pull-requests.plist) | Daily at 5:15 and 18:15, running [review-pull-requests.sh](review-pull-requests.sh); see [Review Pull Requests](#review-pull-requests). | `~/Library/Logs/review-pull-requests.log` |
| [com.dblock.newrelic-sweep](LaunchAgents/com.dblock.newrelic-sweep.plist) | Every Saturday at 2:07, before update-dependencies, running [newrelic-sweep.sh](newrelic-sweep.sh). | `~/Library/Logs/newrelic-sweep.log` |

The Claude jobs share [sweep-lib.sh](sweep-lib.sh), which has the lock, the alert and notification, the unattended Claude run, and the result counts.

### SSH Fallback

The jobs that fetch, pull or push (`update-profile.sh`, `update-dependencies.sh`, `improve-ci.sh`, [git-sync-forks](../../bash/bin/git-sync-forks) and [git-delete-merged](../../bash/bin/git-delete-merged)) source [github-ssh-fallback](../../bash/bin/github-ssh-fallback) first. It checks `ssh -T git@github.com`, and when that fails, as it does while the 1Password SSH agent is locked, and `gh` is logged in, it sets per-process git settings that rewrite `git@github.com:` remotes to HTTPS with `gh auth git-credential`. No git config file changes. It also sets `GITHUB_SSH_FALLBACK=1`, and the prompts of the unattended Claude runs tell Claude that git already uses `gh` over HTTPS when it is set, so it doesn't ask about SSH. The fallback needs a valid `gh` login, so an expired SAML authorization still fails. Test it with `bash bash/bin/github-ssh-fallback.test.sh`.

## Spotlight

[spotlight.sh](spotlight.sh) installs [mdexclude](https://github.com/mattt/mdexclude) with Homebrew and excludes `~/source`, `~/.claude` and the Dropbox folder that [mongodb-backup](../../bash/bin/mongodb-backup) writes to from Spotlight, the same as System Settings, Spotlight, Search Privacy. Agents and backups constantly write to these folders, and indexing them takes a lot of CPU under load. The rest of Dropbox stays indexed. Rerun it on a new Mac; folders that are already excluded are skipped. Files in excluded folders no longer appear in Spotlight search or `mdfind`.

## New Relic Sweep

[newrelic-sweep.sh](newrelic-sweep.sh) runs the [newrelic-sweep](../../agents/skills/newrelic-sweep/SKILL.md) skill unattended with Claude Code every Saturday at 2:07, before update-dependencies starts, and writes each report to `~/Library/Logs/newrelic-sweep/<date>.md`, with the raw JSON output, including cost, next to it. It only reports; it opens no PRs and changes nothing. Its New Relic key and excluded apps live in `~/.config/newrelic/config.yml`, which is not in this repository. Test it with `scripts/osx/newrelic-sweep.sh --dry-run`, which verifies access and discovers apps.

## Update Dependencies

[update-dependencies.sh](update-dependencies.sh) runs the [update-dependencies](../../agents/skills/update-dependencies/SKILL.md) skill unattended with Claude Code in auto permission mode every Saturday, and writes each report to `~/Library/Logs/update-dependencies/<date>.md`, with the raw JSON output, including cost, next to it. Test it with `scripts/osx/update-dependencies.sh --dry-run`, which discovers projects, lists the ones a sweep would take, and changes nothing. Test the script itself, without running Claude, with `bash scripts/osx/update-dependencies.test.sh`.

Each run takes up to 25 active projects, starting with those that have waited longest. The sweep appends each project's result to `~/Library/Logs/update-dependencies/history.tsv` as `updated`, `current`, `failed` or `blocked`. Blocked projects, and those with a missing or dirty checkout, keep their place in line. A run in which no project ends up `updated` or `current` counts as failed and shows an alert, even when Claude exits normally. Delete the history to start the rotation over.

The sweep skips checkouts with uncommitted changes. It records each clean checkout with [checkout.sh](../../agents/skills/update-dependencies/checkout.sh) before changing it, and returns it to its base branch when done, saving unfinished changes as a patch in `~/Library/Logs/update-dependencies/leftovers/<date>/`. The script does the same for any checkout that is left when a sweep stops partway. Projects skipped for uncommitted changes go to `~/Library/Logs/update-dependencies/dirty.tsv`, and those skipped in two sweeps in a row are listed in the report under Stuck Projects and counted in the notification. Test the checkout script with `bash agents/skills/update-dependencies/checkout.test.sh`.

## Improve CI

[improve-ci.sh](improve-ci.sh) runs the [improve-ci](../../agents/skills/improve-ci/SKILL.md) skill unattended with Claude Code in auto permission mode every Sunday, and writes each report to `~/Library/Logs/improve-ci/<date>.md`, with the raw JSON output, including cost, next to it. Each run judges up to 20 projects and opens PRs for up to 10 of them. It never merges. Results go to `~/Library/Logs/improve-ci/history.tsv`, and a run that completes no project shows an alert. Test it with `scripts/osx/improve-ci.sh --dry-run`, which lists the projects a sweep would judge and changes nothing. Test the script itself, without running Claude, with `bash scripts/osx/improve-ci.test.sh`.

It uses the Claude Code login from the Keychain. If a scheduled run cannot authenticate, create a long-lived token with `claude setup-token` and provide it as `CLAUDE_CODE_OAUTH_TOKEN` outside this repository.

## Review Pull Requests

[review-pull-requests.sh](review-pull-requests.sh) runs the [review-pull-requests](../../agents/skills/review-pull-requests/SKILL.md) skill twice a day, and writes each report to `~/Library/Logs/review-pull-requests/<date>-<time>.md`. It reviews other people's pull requests in the projects listed in [projects.yml](../../agents/skills/review-pull-requests/projects.yml), allows CI for first-time contributors, comments, and recommends what to approve. It never approves or merges. It posts a notification only when something changed, and shows an alert when something failed.

To try it without changing anything on GitHub, pass `--dry-run`. Test one pull request with `scripts/osx/review-pull-requests.sh --dry-run --pr owner/repo#7`. Test the scripts, without running Claude, with `bash scripts/osx/review-pull-requests.test.sh` and `python3 -I agents/skills/review-pull-requests/review.test.py`.

## Update Profile

[update-profile.sh](update-profile.sh) pulls `~/source/dblock/master`, which must be clean and on `master`, and runs its `scripts/profile.py` to refresh star, contributor and last-updated annotations. When the tool reports projects that qualify but are not listed, or listed projects that no longer qualify, it runs Claude Code unattended in auto permission mode to add, exclude or remove them following that repository's `AGENTS.md`, writing the report to `~/Library/Logs/update-profile/<date>.md`. Once `scripts/profile.py --check` passes, it commits `README.md`, `projects.json`, `data` and `assets` and pushes to `master`; anything else alerts. The commit subject names the week's changes, such as `Add ado-request-review and 5 more projects, exclude frontrun-lage-poc.` or `Update stars to 49,270 (+10).`, falling back to a generic line when nothing it can name changed. The body lists what changed, from [`update-profile-changes.py`](update-profile-changes.py): the star total, each changed star and contributor count, the contributions in the last year, and the projects added, removed and excluded. Test it with `scripts/osx/update-profile.sh --dry-run`, which reports what would change, leaves the checkout as it was and does not run Claude. Test the commit message summary with `python3 -I scripts/osx/update-profile-changes.test.py`.

## MongoDB Backup

[mongodb-backup](../../bash/bin/mongodb-backup) backs up every database of each MongoDB cluster in the DigitalOcean account that `doctl` is authenticated to, into a directory named after the cluster under `~/Dropbox/Personal/DigitalOcean/mongo/backup`. It discovers clusters with `doctl databases list` on each run, so no connection details are stored in this repository or anywhere else. Each cluster directory keeps `daily/YYYY-MM-DD/<db>.dump.gz` for 30 days and `YYYY/<db>/YYYY-MM-<db>.dump.gz` with the last snapshot of each month. Restore a database with `mongorestore --uri=<uri> --gzip --archive=<file>`.

Credentials are a generic password in the login keychain, with the connection string `<host>/?tls=true&authSource=admin&replicaSet=<cluster name>` as its service and your user name as its account, storing `username:password`. Run `mongodb-backup` once from a terminal to be asked for them; the scheduled job fails rather than prompts when they are missing. Find them in Keychain Access by searching for the cluster host, view them with `security find-generic-password -s "<uri>" -w`, and delete them to be asked again with `security delete-generic-password -s "<uri>"`.

On a new Mac, authenticate `doctl` with `doctl auth init`, run `mongodb-backup` once from a terminal to store the credentials (the `doadmin` password is in the DigitalOcean console), and run [schedule.sh](schedule.sh).

When a job fails, it shows an alert that stays until dismissed, with an Open button for the backup log, which includes the full `mongodump` output, or the sweep report; it gives up after 12 hours and is skipped when the job runs in a terminal. A finished sweep also posts a notification.
