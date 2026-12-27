---
name: review-pull-requests
description: Review open pull requests from other people in the projects listed in projects.yml - allow CI for first-time contributors, comment on problems, and recommend what to approve, but never approve or merge. Use when asked to run or explain the pull request review sweep, or to review one contributor pull request with it.
---

# Review Pull Requests

[`review.py`](review.py) reviews other people's pull requests in the projects listed in [projects.yml](projects.yml), and in `~/.config/review-pull-requests/projects.local.yml` for private ones. Claude reads the code and returns a verdict, following [reviewer.md](reviewer.md). The script does everything else. It has no way to approve or merge.

## Run It

- `scripts/osx/review-pull-requests.sh --dry-run` reviews, but changes nothing on GitHub.
- `--pr owner/repo#7` takes one pull request, whenever it was updated.
- `--since 2026-12-01` also takes pull requests updated since that date, when it is before the first run. Otherwise the sweep takes those updated since its first run.

Run it without `--dry-run` only when the user asks, since it comments as the user. Give the user the report it names, starting with what is ready to approve. Never approve or merge a pull request, and never allow CI or comment outside the script.

## What It Does

It skips drafts, bots, the user's own pull requests, and commits it already reviewed. For the others it does the following:

1. Claude reviews the change in a folder with copies of the code before and after, the diff, and the discussion. It can only read files there. Contributors' code never runs on this computer.
2. If CI waits for approval and Claude finds nothing suspicious, the script allows it. CI stays waiting, and the report says why, when the change touches workflows or actions, when Claude could not read all of it, or when a waiting workflow may use a runner that is not one of GitHub's standard ones. The script reads the workflows, and the reusable workflows they call, to find out.
3. The script posts one comment with the problems that nobody raised yet. It asks to squash when there is more than one commit, and to rebase when there are merge conflicts, once each time that is needed.
4. It posts a review that says what the change does, tags the user, and recommends approving it, when the review is clean, CI is green, there is one commit and no conflicts, auto-merge is off, no other maintainer has requested changes, and the user has not requested changes or written on it after the review.

Nothing is posted about a suspicious change. It is only in the report. Later commits are held back too, until the user writes on the pull request.

A new commit gets a new review, unless a squash or rebase left the diff the same, including its line numbers. So does a new target branch. A recommendation is a comment on one commit, not an approval, so it stays when a later commit has problems, and the comment about those follows it. A hidden mark at the end of everything the script posts tells it from what the user writes.

If anyone pushes or writes on the pull request while the script works on it, it stops and the next run looks again.

## Limits

A review costs at most $5 and a run about $25, with at most 10 reviews in a run. The rest wait for the next run. A run stops reviewing after Claude fails twice in a row. A commit that Claude could not review twice, because of time or cost, is left for the user.

State and reports are in `~/Library/Logs/review-pull-requests`. Dry runs keep a separate state, so the first real run does not count what they did.

Test the script with `python3 -I review.test.py`.
