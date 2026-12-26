#!/usr/bin/env python3
"""Reviews other people's pull requests in the projects listed in projects.yml, and never merges.

Claude reads the code in a folder of its own, with no shell, network or GitHub access, and returns a verdict. This
script does the rest: it allows CI to run, posts one comment, approves, or withdraws its own approval.

Usage: python3 -I review.py [--dry-run] [--since YYYY-MM-DD] [--pr owner/repo#N] [--report FILE]
  --dry-run  Review, but change nothing on GitHub, and report what would be done. Keeps a separate state.
  --since    Also take pull requests updated since this date, when it is before the first run.
  --pr       Review only this pull request, whenever it was updated.
  --report   Write the report to this file.

Prints one line when something changed since the last run, and nothing otherwise. Exits with 1 when something failed.
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.expanduser("~")
CONFIG_DIR = os.path.join(HOME, ".config", "review-pull-requests")
LOG_DIR = os.path.join(HOME, "Library", "Logs", "review-pull-requests")
GIT_URL = os.environ.get("REVIEW_GIT_URL", "https://github.com")
RETRY_SECONDS = float(os.environ.get("REVIEW_RETRY_SECONDS", "3"))

MODEL = "fable"
PR_BUDGET = 5.0
RUN_BUDGET = 25.0
MAX_REVIEWS = 10
MAX_FAILURES = 2
REVIEW_TIMEOUT = 1800
MAX_DIFF = 1_000_000
MAX_DISCUSSION = 200_000
MAX_FINDINGS = 30
MAX_BODY = 1500

# Hidden at the end of everything this script posts, to tell it from what I write by hand, and to find it again.
MARK = "<!-- review-pull-requests: "

# Runners that GitHub hosts at no cost for public repositories. A run on any other runner waits for me.
HOSTED = re.compile(r"ubuntu-(latest|slim|\d\d\.04(-arm)?)|windows-(latest|\d{4}(-vs\d{4})?|11-arm)|"
                    r"macos-(latest|\d\d)(-intel)?")

# Paths on this Mac and tokens, which must never be posted.
PRIVATE = re.compile(r"/private/var/|/var/folders/|\bgh[pousr]_\w{20}|\bgithub_pat_\w|\bsk-ant-", re.I)

# The only changes this script can make on GitHub. Merging is not one of them.
WRITES = (
    ("POST", r"repos/{repo}/actions/runs/\d+/approve"),
    ("POST", r"repos/{repo}/issues/\d+/comments"),
    ("POST", r"repos/{repo}/pulls/\d+/reviews"),
    ("PUT", r"repos/{repo}/pulls/\d+/reviews/\d+/dismissals"),
)

SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["reviewed_everything", "suspicious", "suspicious_reason", "needs_human", "needs_human_reason", "summary",
                 "findings"],
    "properties": {
        "reviewed_everything": {"type": "boolean"},
        "suspicious": {"type": "boolean"},
        "suspicious_reason": {"type": "string"},
        "needs_human": {"type": "boolean"},
        "needs_human_reason": {"type": "string"},
        "summary": {"type": "string"},
        "findings": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["path", "line", "body", "already_raised"],
                "properties": {
                    "path": {"type": "string"},
                    "line": {"type": "integer"},
                    "body": {"type": "string"},
                    "already_raised": {"type": "boolean"},
                },
            },
        },
    },
}


class Failure(Exception):
    """Something went wrong; try again in the next run."""


class ReviewFailure(Failure):
    """Claude returned no verdict, at a cost in dollars, and because of the commit or for a reason of its own."""

    def __init__(self, message, cost, because_of_commit):
        super().__init__(message)
        self.cost = cost
        self.because_of_commit = because_of_commit


class TooLarge(Exception):
    """GitHub has no complete diff, or it is too long to review."""


class Changed(Exception):
    """The pull request changed while it was being reviewed."""


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


# Projects


def parse_projects(text, name):
    """Reads the one shape projects.yml has: a `review:` key with a list of owner/repo."""
    repos, in_list = [], False
    for number, raw in enumerate(text.splitlines(), 1):
        line = re.sub(r"(^|\s)#.*$", "", raw).rstrip()
        if not line:
            continue
        if re.fullmatch(r"review:(\s*\[\])?", line):
            in_list = not line.endswith("]")
            continue
        entry = re.fullmatch(r"\s*-\s+[\"']?([^\"'\s]+)[\"']?", line)
        if not in_list or not entry:
            raise Failure("%s:%d: Expected `review:` and a list of owner/repo." % (name, number))
        repo = entry.group(1)
        if not re.fullmatch(r"[A-Za-z0-9-]+/[A-Za-z0-9._-]+", repo):
            raise Failure("%s:%d: %s is not owner/repo; wildcards are not supported." % (name, number, repo))
        if re.search(r"-ghsa(-[0-9a-z]{4}){3}$", repo, re.I):
            raise Failure("%s:%d: %s is a private security advisory fork." % (name, number, repo))
        repos.append(repo)
    return repos


def load_projects():
    repos = []
    for name, required in (("projects.yml", True), ("projects.local.yml", False)):
        path = os.path.join(CONFIG_DIR, name)
        if not required and not os.path.exists(path):
            continue
        try:
            with open(path, encoding="utf-8") as f:
                text = f.read()
        except OSError as error:
            raise Failure("Cannot read %s: %s." % (path, error.strerror))
        for repo in parse_projects(text, name):
            if repo.lower() not in [r.lower() for r in repos]:
                repos.append(repo)
    return repos


# GitHub


class GitHub:
    def __init__(self, repos, dry_run):
        self.repos = repos
        self.dry_run = dry_run

    def run(self, args, body=None):
        env = dict(os.environ, GH_PROMPT_DISABLED="1", NO_COLOR="1")
        try:
            done = subprocess.run(["gh", "api"] + args, input=body, capture_output=True, env=env, timeout=120)
        except subprocess.TimeoutExpired:
            return None, "Timed out."
        if done.returncode:
            return None, done.stderr.decode("utf-8", "replace").strip() or "Exit status %d." % done.returncode
        return done.stdout.decode("utf-8", "replace"), None

    def read(self, args):
        for attempt in range(3):
            out, error = self.run(args)
            if error is None:
                return out
            if "HTTP 4" in error:
                break
            time.sleep(RETRY_SECONDS * (attempt + 1))
        raise Failure("gh api %s: %s" % (args[-1], error))

    def get(self, path):
        return json.loads(self.read([path]))

    def list(self, path, key=None):
        """All pages of a list, or of the list under a key."""
        path += ("&" if "?" in path else "?") + "per_page=100"
        pages = json.loads(self.read(["--paginate", "--slurp", path]))
        return [item for page in pages for item in (page[key] if key else page)]

    def diff(self, repo, number):
        try:
            text = self.read(["-H", "Accept: application/vnd.github.diff", "repos/%s/pulls/%d" % (repo, number)])
        except Failure as error:
            if "HTTP 406" in str(error) or "too_large" in str(error):
                raise TooLarge("GitHub has no diff for it because it is too large.")
            raise
        if len(text) > MAX_DIFF:
            raise TooLarge("Its diff is over %d characters." % MAX_DIFF)
        return text

    def file(self, repo, path, ref):
        return self.read(["-H", "Accept: application/vnd.github.raw", "repos/%s/contents/%s?ref=%s" % (repo, path, ref)])

    def write(self, method, repo, path, body=None):
        """Changes something on GitHub, if it is one of WRITES in a listed project, and this is not a dry run."""
        path = "repos/%s/%s" % (repo, path)
        allowed = any(method == m and re.fullmatch(p.format(repo=re.escape(repo)), path) for m, p in WRITES)
        if self.dry_run or repo not in self.repos or not allowed:
            raise RuntimeError("Refusing to %s %s." % (method, path))
        if path.endswith("/reviews") and (body or {}).get("event") != "APPROVE":
            raise RuntimeError("Refusing to post a review that is not an approval.")
        # Not retried, since a request that seemed to fail may have gone through.
        out, error = self.run(["-X", method, path, "--input", "-"], json.dumps(body or {}).encode())
        if error is not None:
            raise Failure("gh api -X %s %s: %s" % (method, path, error))
        return json.loads(out) if out.strip() else {}


# Reading a pull request


def fetch_pull(github, repo, number):
    """The pull request, waiting a little for GitHub to work out whether it has conflicts."""
    for attempt in range(4):
        pull = github.get("repos/%s/pulls/%d" % (repo, number))
        if pull["state"] != "open" or pull["mergeable"] is not None:
            break
        time.sleep(RETRY_SECONDS)
    return pull


def diff_hash(pull, diff):
    """Identifies a diff, or is None when it has content that the text of a diff leaves out."""
    lines = [pull["base"]["ref"]]
    # Only a line feed ends a line here. Others that Python knows, such as a carriage return, can be inside one.
    for line in diff.split("\n"):
        if line.startswith(("Binary files ", "GIT binary patch")) or "\ufffd" in line:
            return None
        if not line.startswith("index "):
            lines.append(line)
    return hashlib.sha256("\n".join(lines).encode()).hexdigest()


def ci_state(github, repo, sha):
    """Returns waiting, failed, running, none or green, with the waiting runs or the names of the failed checks."""
    runs = github.list("repos/%s/actions/runs?head_sha=%s" % (repo, sha), "workflow_runs")
    waiting = [r for r in runs if "action_required" in (r["status"], r["conclusion"]) and r["head_sha"] == sha]
    if waiting:
        return "waiting", waiting
    checks = github.list("repos/%s/commits/%s/check-runs" % (repo, sha), "check_runs")
    statuses = github.list("repos/%s/commits/%s/status" % (repo, sha), "statuses")
    failed = [c["name"] for c in checks
              if c["status"] == "completed" and c["conclusion"] not in ("success", "skipped", "neutral")]
    failed += [s["context"] for s in statuses if s["state"] in ("failure", "error")]
    # A workflow that could not start has no checks. Workflows for pull_request_target run other code than this.
    latest = {}
    for run in runs:
        if run["event"] == "pull_request" and run["id"] > latest.get(run["workflow_id"], {"id": 0})["id"]:
            latest[run["workflow_id"]] = run
    failed += [r["name"] for r in latest.values() if r["conclusion"] in ("failure", "startup_failure", "timed_out")]
    if failed:
        return "failed", sorted(set(failed))
    if any(r["status"] != "completed" for r in runs + checks) or any(s["state"] == "pending" for s in statuses):
        return "running", []
    if any(c["conclusion"] == "success" for c in checks) or any(s["state"] == "success" for s in statuses):
        return "green", []
    return "none", []


def changes_ci(paths):
    return any(p.startswith(".github/") or os.path.basename(p) in ("action.yml", "action.yaml") for p in paths)


def yaml_values(text, key):
    """Every value a key has anywhere in a workflow, including the default of an input. None stands for one that this
    cannot read, since it knows only the usual ways to write a workflow."""
    lines = [re.sub(r"(^|\s)#.*$", "", line).rstrip() for line in text.split("\n")]
    lines = [line for line in lines if line.strip()]
    values = []
    for number, line in enumerate(lines):
        for match in re.finditer(r"(?:^|(?<=[\s{,]))[\"']?%s[\"']?\s*:(?=\s|$)" % re.escape(key), line):
            value = line[match.end():].strip()
            if "{" in line[:match.start()]:
                value = re.split(r"[,}]", value)[0].strip()
            if value:
                listed = re.fullmatch(r"\[(.*)\]", value)
                values += [v.strip().strip("\"'") for v in (listed.group(1).split(",") if listed else [value])]
                continue
            children = []
            for child in lines[number + 1:]:
                indent = len(child) - len(child.lstrip())
                if indent < match.start() or indent == match.start() and not child.lstrip().startswith("- "):
                    break
                children.append(child.strip())
            defaults = [c[len("default:"):].strip() for c in children if c.startswith("default:")]
            if children and all(re.fullmatch(r"- [^:{]+", c) for c in children):
                values += [c[2:].strip().strip("\"'") for c in children]
            elif any(re.match(r"(description|type|required):", c) for c in children):
                values += [d.strip("\"'") for d in defaults]
            else:
                values.append(None)
    return values


def only_hosted_runners(github, repo, path, ref, caller="", depth=0):
    """Whether every job of a workflow, and of the workflows it calls, certainly runs on a runner in HOSTED."""
    if depth > 3 or not re.fullmatch(r"\.github/workflows/[\w.-]+", path):
        return False
    try:
        text = github.file(repo, path, ref)
    except Failure as error:
        if "HTTP 404" in str(error):
            return False
        raise

    def hosted(value):
        return bool(value and HOSTED.fullmatch(value))

    runners = yaml_values(text, "runs-on")
    for runner in runners:
        variable = re.fullmatch(r"\$\{\{\s*(matrix|inputs)\.([\w.-]+)\s*\}\}", runner or "")
        if variable:
            key = variable.group(2).split(".")[-1]
            values = yaml_values(text, key) + (yaml_values(caller, key) if variable.group(1) == "inputs" else [])
            values = [v for v in values if v != runner]
            if not values or not all(hosted(v) for v in values):
                return False
        elif not hosted(runner):
            return False
    calls = [u for u in yaml_values(text, "uses") if u is None or ".github/workflows/" in u]
    for call in calls:
        remote = re.fullmatch(r"([\w.-]+/[\w.-]+)/(\.github/workflows/[\w.-]+)@([\w./-]+)", call or "")
        if remote:
            target = remote.groups()
        elif call and call.startswith("./"):
            target = (repo, call[2:], ref)
        else:
            return False
        if not only_hosted_runners(github, *target, caller=text, depth=depth + 1):
            return False
    return bool(runners or calls)


class Discussion:
    def __init__(self, github, repo, number, me):
        self.me = me
        self.reviews = github.list("repos/%s/pulls/%d/reviews" % (repo, number))
        self.comments = github.list("repos/%s/issues/%d/comments" % (repo, number))
        self.inline = github.list("repos/%s/pulls/%d/comments" % (repo, number))
        self.entries = sorted(
            [(c["created_at"], author(c), c["body"] or "", "") for c in self.comments]
            + [(c["created_at"], author(c), c["body"] or "", "%s:%s" % (c["path"], c.get("line") or "")) for c in self.inline]
            + [(r["submitted_at"], author(r), r["body"] or "", r["state"]) for r in self.reviews if r.get("submitted_at")])

    def my_review(self):
        """My latest approval, request for changes, or dismissed review."""
        mine = [r for r in self.reviews
                if author(r) == self.me and r["state"] in ("APPROVED", "CHANGES_REQUESTED", "DISMISSED")]
        return mine[-1] if mine else None

    def script_reviews(self):
        """The approvals that this script gave, also when they were dismissed since."""
        return [r for r in self.reviews if author(r) == self.me and MARK in (r["body"] or "")]

    def by_hand(self):
        """How many times I wrote something myself."""
        return sum(who == self.me and MARK not in body for _, who, body, _ in self.entries)

    def commented(self, mark):
        """When this script last posted a comment with the mark, or None."""
        times = [c["created_at"] for c in self.comments if author(c) == self.me and mark in (c["body"] or "")]
        return max(times) if times else None

    def asked(self, word, since=""):
        for at, who, body, _ in self.entries:
            # A problem in a comment of this script can have the word in it too.
            pattern = "Please " + word if MARK in body else r"\b" + word
            if who == self.me and at >= since and re.search(pattern, body, re.I):
                return True
        return False

    def replied(self, who, since):
        """Whether someone wrote after the given time, and I have not answered."""
        theirs = [at for at, a, body, _ in self.entries if a == who and at > since and body]
        mine = [at for at, a, _, _ in self.entries if a == self.me and at > since]
        return bool(theirs) and (not mine or max(mine) < max(theirs))

    def text(self, pull):
        parts = ["# %s\n\nOpened by %s.\n\n%s" % (pull["title"], author(pull), pull["body"] or "")]
        parts += ["## %s, %s%s\n\n%s" % (who, at, ", " + where if where else "", body)
                  for at, who, body, where in self.entries if body or where]
        text = "\n\n".join(parts)
        return text if len(text) <= MAX_DISCUSSION else text[:MAX_DISCUSSION] + "\n\nThe rest was cut."


def author(item):
    return (item.get("user") or {}).get("login") or "ghost"


# Reviewing


def git(folder, args, **env):
    clean = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    clean.update(GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1", GIT_TERMINAL_PROMPT="0",
                 GIT_LFS_SKIP_SMUDGE="1", **env)
    try:
        done = subprocess.run(["git", "-C", folder] + args, capture_output=True, env=clean, timeout=600)
    except subprocess.TimeoutExpired:
        raise Failure("git timed out.")
    if done.returncode:
        raise Failure("git: %s" % (done.stderr.decode("utf-8", "replace").strip()))


def export_code(repo, commits, git_dir, target):
    """Writes the files of each commit to a folder, without hooks, filters or symlinks, so that nothing in them runs."""
    os.mkdir(git_dir)
    git(git_dir, ["init", "--quiet", "--bare"])
    git(git_dir, ["-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential", "fetch", "--quiet",
                  "--depth=1", "--no-tags", "%s/%s.git" % (GIT_URL, repo)] + sorted(set(commits.values())))
    for name, sha in commits.items():
        index = {"GIT_INDEX_FILE": os.path.join(git_dir, name + ".index")}
        os.mkdir(os.path.join(target, name))
        git(git_dir, ["read-tree", sha], **index)
        git(git_dir, ["-c", "core.symlinks=false", "--work-tree", target, "checkout-index", "--all", "--force",
                      "--prefix=%s/" % name], **index)


def ask_claude(folder, repo, number, tmp):
    """Returns the verdict and its cost in dollars."""
    with open(os.path.join(HERE, "reviewer.md"), encoding="utf-8") as f:
        prompt = f.read() + "\nThe pull request is %s#%d.\n" % (repo, number)
    # No GitHub token and no API key, so that Claude uses the subscription login and has nothing to leak.
    env = {k: os.environ[k] for k in ("HOME", "USER", "PATH", "LANG", "CLAUDE_CODE_OAUTH_TOKEN") if k in os.environ}
    env.update(TMPDIR=tmp, CLAUDE_CODE_DISABLE_1M_CONTEXT="1")
    command = ["claude", "-p", prompt, "--model", MODEL, "--max-budget-usd", str(PR_BUDGET), "--restricted",
               "--safe-mode", "--strict-mcp-config", "--tools", "Read,Grep,Glob", "--disable-slash-commands",
               "--no-session-persistence", "--permission-prompts", "none", "--output-format", "json",
               "--json-schema", json.dumps(SCHEMA)]
    try:
        done = subprocess.run(command, cwd=folder, env=env, stdin=subprocess.DEVNULL, capture_output=True,
                              timeout=REVIEW_TIMEOUT)
    except subprocess.TimeoutExpired:
        raise ReviewFailure("Claude timed out.", PR_BUDGET, True)
    try:
        result = json.loads(done.stdout)
        cost = float(result.get("total_cost_usd") or 0)
    except (ValueError, AttributeError):
        raise ReviewFailure("Claude exited with status %d and no result: %s"
                            % (done.returncode, done.stderr.decode("utf-8", "replace").strip()[:300]), 0, False)
    verdict, subtype = result.get("structured_output"), str(result.get("subtype") or "unknown error")
    failed = bool(done.returncode or result.get("is_error"))
    if failed or not valid_verdict(verdict):
        # Not when Claude is down, the login expired, or the subscription reached its limit.
        raise ReviewFailure("Claude returned no verdict: %s." % subtype, cost, not failed or subtype.startswith("error_max"))
    return verdict, cost


def valid_verdict(verdict):
    """Claude Code enforces the schema; this makes sure that a missing answer never passes for a clean review."""
    return (isinstance(verdict, dict) and set(verdict) == set(SCHEMA["required"])
            and all(isinstance(verdict[k], bool) for k in ("reviewed_everything", "suspicious", "needs_human"))
            and all(isinstance(verdict[k], str) for k in ("suspicious_reason", "needs_human_reason", "summary"))
            and isinstance(verdict["findings"], list)
            and all(isinstance(f, dict) and isinstance(f.get("path"), str) and isinstance(f.get("body"), str)
                    and isinstance(f.get("line"), int) and isinstance(f.get("already_raised"), bool)
                    for f in verdict["findings"]))


def locate(findings, head):
    """Keeps the path and line of each finding only when the file and line exist, since they become links."""
    located = []
    for finding in findings:
        path, line = os.path.normpath(finding["path"]), finding["line"]
        path = path[len("head/"):] if path.startswith("head/") else path
        full = os.path.join(head, path)
        if path.startswith(("/", "..")) or not os.path.isfile(full):
            path, line = None, None
        else:
            with open(full, "rb") as f:
                line = line if 0 < line <= len(f.read().splitlines()) else None
        located.append(dict(finding, path=path, line=line))
    return located


# Writing to people


def tame(text):
    """One line of text that Claude wrote after reading a stranger's code, as Markdown that shows the text as it is. It
    cannot notify people, link anywhere, or hide anything. Only code between single backticks keeps its format."""
    text = "".join(" " if c.isspace() else c for c in text if c.isspace() or unicodedata.category(c)[0] != "C")
    text = " ".join(text.split())[:MAX_BODY]
    pieces = []
    for number, part in enumerate(re.split(r"`([^`]+)`", text)):
        if number % 2:
            pieces.append("`%s`" % part)
            continue
        for word in re.split(r"( )", part):
            # Links, people, and issues in other projects, which would show that they were mentioned.
            if re.search(r"://|www\.|@|/[\w.-]+#\d", word, re.I):
                word = "`%s`" % word.replace("`", "")
            else:
                word = re.sub(r"([\\`*_\[\]<>&~|$])", r"\\\1", word)
            if word:
                pieces.append(word)
    joined = ""
    for piece in pieces:
        joined += (" " if joined.endswith("`") and piece.startswith("`") else "") + piece
    # Not a heading or a list.
    return re.sub(r"^(\d*)([#+.)-])", r"\1\\\2", joined)


def marker(base, sha, what=""):
    """The hidden mark for what this script posts about a commit and its target branch."""
    return "%s%s%s" % (MARK, hashlib.sha256(("%s\n%s" % (base, sha)).encode()).hexdigest()[:16], what and " " + what)


def write_comment(repo, sha, me, base, findings, squash, rebase):
    parts = ["This review was written by an AI (Claude) on behalf of `@%s`." % me]
    lines = []
    for finding in findings[:MAX_FINDINGS]:
        where = ""
        if finding["path"]:
            label = finding["path"] + (":%d" % finding["line"] if finding["line"] else "")
            if re.fullmatch(r"[\w.+/-]+", finding["path"], re.ASCII):
                anchor = "#L%d" % finding["line"] if finding["line"] else ""
                where = "[`%s`](https://github.com/%s/blob/%s/%s%s): " % (label, repo, sha, finding["path"], anchor)
            else:
                where = tame(label) + ": "
        lines.append("- " + where + tame(finding["body"]))
    if len(findings) > MAX_FINDINGS:
        lines.append("- There are %d more problems, which are not listed here." % (len(findings) - MAX_FINDINGS))
    if lines:
        parts.append("\n".join(lines))
    asks = []
    if squash:
        asks.append("Please squash the commits into one.")
    if rebase:
        asks.append("Please rebase on `%s`, since there are merge conflicts." % base.replace("`", ""))
    if asks:
        parts.append(" ".join(asks))
    parts.append(marker(base, sha, "findings" if findings else "") + " -->")
    return "\n\n".join(parts)


def private_words():
    """Things that must never be posted, besides PRIVATE: my email address, and my and this script's folders."""
    temporary = os.path.join(tempfile.gettempdir(), "review-")
    words = [HOME, temporary, os.path.realpath(temporary)]
    try:
        done = subprocess.run(["git", "config", "--global", "user.email"], capture_output=True, text=True, timeout=30)
        words.append(done.stdout.strip())
    except (OSError, subprocess.TimeoutExpired):
        pass
    return [w.lower() for w in words if len(w) > 1]


# The sweep


class Sweep:
    def __init__(self, options):
        self.dry_run = options.dry_run
        self.only = options.pr
        self.repos = load_projects()
        self.github = GitHub(self.repos, self.dry_run)
        self.me = self.github.get("user")["login"]
        self.private = private_words()
        self.state_path = os.path.join(LOG_DIR, "dry-run-state.json" if self.dry_run else "state.json")
        self.state = self.load_state()
        self.state.setdefault("since", now())
        if options.since:
            self.state["since"] = min(self.state["since"], options.since + "T00:00:00Z")
        self.state.setdefault("pulls", {})
        self.cost = 0.0
        self.reviews = 0
        self.failures = 0
        self.changed = 0
        self.errors = []
        self.actions = []
        self.comments = []
        self.groups = {"ready": [], "you": [], "waiting": [], "deferred": []}

    def load_state(self):
        try:
            with open(self.state_path, encoding="utf-8") as f:
                return json.load(f)
        except FileNotFoundError:
            return {}
        except ValueError:
            # Starting over would repeat comments, so leave it to a person.
            raise Failure("%s is not valid JSON. Fix it, or delete it to start over." % self.state_path)

    def save(self):
        os.makedirs(LOG_DIR, exist_ok=True)
        temporary = self.state_path + ".tmp"
        with open(temporary, "w", encoding="utf-8") as f:
            json.dump(self.state, f, indent=2, sort_keys=True)
        os.replace(temporary, self.state_path)

    def run(self):
        self.save()
        for repo in self.repos:
            if self.only and self.only[0] != repo:
                continue
            try:
                pulls = self.github.list("repos/%s/pulls?state=open&sort=created&direction=asc" % repo)
            except (Failure, ValueError) as error:
                self.errors.append("%s: %s" % (repo, error))
                continue
            if not self.only:
                keys = {"%s#%d" % (repo, p["number"]) for p in pulls}
                for key in [k for k in self.state["pulls"] if k.startswith(repo + "#") and k not in keys]:
                    self.forget(key)
            for pull in pulls:
                if self.wanted(repo, pull):
                    self.isolate(repo, pull)
            self.save()

    def forget(self, key):
        """Forgets a pull request, unless it was suspicious, since its author can open it again."""
        if not self.state["pulls"][key].get("suspected"):
            del self.state["pulls"][key]

    def wanted(self, repo, pull):
        if self.only and self.only[1] != pull["number"]:
            return False
        if pull["draft"] or author(pull) == self.me or (pull.get("user") or {}).get("type") == "Bot":
            return False
        # CI finishing does not count as an update, so keep looking at those already in the state.
        known = "%s#%d" % (repo, pull["number"]) in self.state["pulls"]
        return bool(self.only) or known or pull["updated_at"] >= self.state["since"]

    def isolate(self, repo, pull):
        """Handles one pull request, so that a problem with it does not stop the others."""
        key = "%s#%d" % (repo, pull["number"])
        entry = self.state["pulls"].setdefault(key, {})
        try:
            group, text = self.handle(repo, pull["number"], entry)
        except Changed:
            group, text = "waiting", "It changed during the review, so the next run looks again."
        except (Failure, ValueError, KeyError, OSError) as error:
            message = error.args[0] if isinstance(error, Failure) else "%s: %s" % (type(error).__name__, error)
            self.errors.append("%s: %s" % (key, message))
            self.save()
            return
        if group is None:
            self.forget(key)
            return
        if [group, text] != entry.get("reported"):
            if group != "deferred":
                self.changed += 1
            entry["reported"] = [group, text]
        self.groups[group].append("- https://github.com/%s/pull/%d (%s, by %s): %s" % (
            repo, pull["number"], plain(pull["title"]), author(pull), text))
        self.save()

    def handle(self, repo, number, entry):
        """Does what is due for one pull request, and returns its group in the report and a line about it."""
        pull = fetch_pull(self.github, repo, number)
        if pull["state"] != "open" or pull["draft"]:
            return None, None
        sha, base = pull["head"]["sha"], pull["base"]["ref"]
        discussion = Discussion(self.github, repo, number, self.me)
        mine = discussion.my_review()
        by_hand = mine and MARK not in (mine["body"] or "")
        if by_hand and mine["state"] == "APPROVED" and mine["commit_id"] == sha:
            return "waiting", "You approved this commit."

        self.adopt(discussion, entry)
        if (entry.get("sha"), entry.get("base")) != (sha, base):
            try:
                deferred = self.review(repo, pull, discussion, entry)
            except Failure:
                self.withdraw(repo, pull, entry, discussion)
                raise
            if deferred:
                self.withdraw(repo, pull, entry, discussion)
                return deferred
            self.adopt(discussion, entry)
        verdict, suspected = entry["verdict"], entry.get("suspected")
        if suspected and not verdict["suspicious"] and discussion.by_hand() > suspected["by_hand"]:
            del entry["suspected"]
            suspected = None
        clean = not (suspected or verdict["needs_human"] or verdict["findings"])

        ci, detail = ci_state(self.github, repo, sha)
        if not clean or ci == "failed":
            discussion = self.withdraw(repo, pull, entry, discussion)

        if suspected:
            return "you", "**%s, so CI was not allowed and nothing was posted.** %s" % (
                "Suspicious" if verdict["suspicious"] else "An earlier commit was suspicious, and you have not written on "
                "the pull request since", plain(suspected["reason"]))
        if verdict.get("unreviewed"):
            return "you", verdict["needs_human_reason"]

        blocked = ""
        if ci == "waiting":
            blocked = self.allow_ci(repo, pull, discussion, entry, detail)
        self.comment(repo, pull, discussion, entry)

        if blocked:
            return "you", "CI is waiting for you to allow it, because %s." % blocked
        if verdict["needs_human"]:
            return "you", plain(verdict["needs_human_reason"])
        commented = discussion.commented(marker(base, sha))
        if commented and discussion.replied(author(pull), commented):
            return "you", "The author replied to the review without changing the code."
        if verdict["findings"]:
            return "waiting", "%d unresolved in the review." % len(verdict["findings"])
        asks = [name for name, due in (("squash", pull["commits"] > 1), ("rebase", pull["mergeable"] is False)) if due]
        if asks:
            return "waiting", "The review is clean; the author was asked to %s." % " and ".join(asks)
        if ci == "waiting":
            return "waiting", "The review is clean and CI %s." % ("would be allowed" if self.dry_run else "was allowed")
        if ci == "failed":
            return "waiting", "The review is clean, but CI failed: %s." % plain(", ".join(detail))
        if ci == "running":
            return "waiting", "The review is clean and CI is running."
        if ci == "none":
            return "you", "The review is clean, but no CI ran."
        if pull["mergeable"] is None:
            return "waiting", "The review is clean; GitHub has not said yet whether it has conflicts."
        if by_hand and mine["state"] == "CHANGES_REQUESTED":
            return "you", "It looks ready, but you requested changes."
        covering = [r for r in discussion.script_reviews() if r["id"] == entry.get("covers")]
        if covering and covering[0]["state"] == "APPROVED":
            return "ready", "Approved. " + plain(verdict["summary"])
        if pull.get("auto_merge"):
            return "you", "It looks ready, but auto-merge is on, so approving could merge it."
        if covering and covering[0]["id"] not in entry.get("withdrawn", []):
            return "you", "It looks ready, but the approval of this commit was dismissed."
        if discussion.by_hand() > entry["by_hand"]:
            return "you", "It looks ready, but you wrote on it after the review."
        return self.approve(repo, pull, discussion, entry)

    def adopt(self, discussion, entry):
        """Picks up what an earlier run wrote for the commit in the state, in case it failed before it saved that."""
        if not entry.get("sha"):
            return
        mark = marker(entry.get("base"), entry["sha"])
        if discussion.commented(mark + " findings"):
            entry["posted"] = True
        for review in discussion.script_reviews():
            if mark in review["body"]:
                entry["covers"] = review["id"]

    def review(self, repo, pull, discussion, entry):
        """Fills in the verdict for the current commit. Returns a group and line when that has to wait."""
        number, sha, base = pull["number"], pull["head"]["sha"], pull["base"]["ref"]
        fresh = {"sha": sha, "base": base, "posted": False, "covers": None, "by_hand": discussion.by_hand()}
        try:
            diff = self.github.diff(repo, number)
        except TooLarge as error:
            entry.update(fresh, diff=None, verdict=unreviewed("%s Review it yourself." % error), ci_blocked="")
            return None
        # GitHub returns the latest diff, which has to be the one of this commit.
        self.confirm(repo, pull)
        digest = diff_hash(pull, diff)
        if digest and entry.get("diff") == digest:
            # Squashed or rebased with the same changes, so the review still stands.
            entry["sha"] = sha
            self.actions.append("Carried the review of %s#%d over to a new commit with the same changes." % (repo, number))
            return None
        if entry.get("failed_sha") == sha and entry.get("failed_count", 0) >= MAX_FAILURES:
            return "you", "Claude failed to review this commit %d times. Review it yourself." % MAX_FAILURES
        if self.failures >= MAX_FAILURES or self.reviews >= MAX_REVIEWS or self.cost + PR_BUDGET > RUN_BUDGET:
            return "deferred", "Not reviewed yet."

        files = self.github.list("repos/%s/pulls/%d/files" % (repo, number))
        paths = [p for f in files for p in (f["filename"], f.get("previous_filename")) if p]
        with tempfile.TemporaryDirectory(prefix="review-") as tmp:
            tmp = os.path.realpath(tmp)
            folder = os.path.join(tmp, "review")
            os.mkdir(folder)
            export_code(repo, {"base": pull["base"]["sha"], "head": sha}, os.path.join(tmp, "git"), folder)
            for name, text in (("diff.patch", diff), ("discussion.md", discussion.text(pull))):
                with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
                    f.write(text)
            self.reviews += 1
            try:
                verdict, cost = ask_claude(folder, repo, number, tmp)
            except ReviewFailure as error:
                self.failures += 1
                self.cost += error.cost
                if error.because_of_commit:
                    same = entry.get("failed_sha") == sha
                    entry.update(failed_sha=sha, failed_count=entry.get("failed_count", 0) + 1 if same else 1)
                raise
            self.failures = 0
            self.cost += cost
            verdict["findings"] = locate(verdict["findings"], os.path.join(folder, "head"))
        blocked = ""
        if not verdict["reviewed_everything"]:
            blocked = "Claude could not read the whole change"
            verdict["needs_human"] = True
            verdict["needs_human_reason"] = verdict["needs_human_reason"] or blocked + "."
        elif changes_ci(paths):
            blocked = "it changes workflows or actions"
        entry.update(fresh, diff=digest, verdict=verdict, ci_blocked=blocked)
        if verdict["suspicious"]:
            entry["suspected"] = {"reason": verdict["suspicious_reason"], "by_hand": discussion.by_hand()}
        self.actions.append("Reviewed %s#%d for $%.2f." % (repo, number, cost))
        self.save()
        return None

    def confirm(self, repo, pull, discussion=None):
        """Fetches the pull request again right before a change, and stops if it is no longer what was reviewed, or if
        someone wrote on it since."""
        fresh = fetch_pull(self.github, repo, pull["number"])
        if (fresh["state"] != "open" or fresh["draft"] or fresh["head"]["sha"] != pull["head"]["sha"]
                or fresh["base"]["ref"] != pull["base"]["ref"]):
            raise Changed()
        if discussion and Discussion(self.github, repo, pull["number"], self.me).entries != discussion.entries:
            raise Changed()
        return fresh

    def allow_ci(self, repo, pull, discussion, entry, runs):
        """Lets waiting CI runs start, or returns why not."""
        if entry.get("ci_blocked"):
            return entry["ci_blocked"]
        if any(run["event"] != "pull_request" for run in runs):
            return "a waiting run is not an ordinary pull request run"
        for path in sorted({run["path"] for run in runs}):
            if not only_hosted_runners(self.github, repo, path, pull["base"]["sha"]):
                return "`%s` may use a runner that is not one of GitHub's standard ones" % path.replace("`", "")
        name = "%s#%d" % (repo, pull["number"])
        if self.dry_run:
            self.actions.append("Would allow CI for %s." % name)
            return ""
        self.confirm(repo, pull, discussion)
        for run in runs:
            self.github.write("POST", repo, "actions/runs/%d/approve" % run["id"])
        self.actions.append("Allowed CI for %s." % name)
        return ""

    def comment(self, repo, pull, discussion, entry):
        """Posts new problems, and asks to squash or rebase once for as long as either is needed."""
        sha = pull["head"]["sha"]
        several, conflicts = pull["commits"] > 1, pull["mergeable"] is False
        if not several and entry.get("asked_squash"):
            entry.update(asked_squash=False, squashed_at=now())
        if pull["mergeable"]:
            entry["asked_rebase"] = False
        if several and discussion.asked("squash", entry.get("squashed_at", "")):
            entry["asked_squash"] = True
        squash = several and not entry.get("asked_squash")
        rebase = conflicts and not entry.get("asked_rebase")
        if rebase:
            commit = self.github.get("repos/%s/commits/%s" % (repo, sha))
            rebase = not discussion.asked("rebas", commit["commit"]["committer"]["date"])
        findings = [] if entry.get("posted") else [f for f in entry["verdict"]["findings"] if not f["already_raised"]]
        if not (findings or squash or rebase):
            return
        body = write_comment(repo, sha, self.me, pull["base"]["ref"], findings, squash, rebase)
        plain_body = re.sub(r"\\(.)", r"\1", body)
        if PRIVATE.search(plain_body) or any(word in plain_body.lower() for word in self.private):
            raise Failure("The comment has private details in it, so it was not posted.")
        name = "%s#%d" % (repo, pull["number"])
        if self.dry_run:
            self.actions.append("Would comment on %s." % name)
            self.comments.append((name, body))
        else:
            self.confirm(repo, pull, discussion)
            posted = self.github.write("POST", repo, "issues/%d/comments" % pull["number"], {"body": body})
            self.actions.append("Commented on %s: %s" % (name, posted["html_url"]))
        entry["posted"] = entry["posted"] or bool(findings)
        entry["asked_squash"] = entry.get("asked_squash") or squash
        entry["asked_rebase"] = entry.get("asked_rebase") or rebase
        self.save()

    def approve(self, repo, pull, discussion, entry):
        sha, name = pull["head"]["sha"], "%s#%d" % (repo, pull["number"])
        summary = plain(entry["verdict"]["summary"])
        if self.dry_run:
            if entry.get("would_approve") != sha:
                self.actions.append("Would approve %s." % name)
                entry["would_approve"] = sha
            return "ready", "Would be approved. " + summary
        fresh = self.confirm(repo, pull, discussion)
        if (fresh.get("auto_merge") or not fresh["mergeable"] or fresh["commits"] != 1
                or ci_state(self.github, repo, sha)[0] != "green"):
            raise Changed()
        review = self.github.write("POST", repo, "pulls/%d/reviews" % pull["number"], {
            "event": "APPROVE",
            "commit_id": sha,
            "body": "This approval was written by an AI (Claude) on behalf of `@%s`. The review found no problems, and "
                    "CI passed. A maintainer still decides whether to merge.\n\n%s -->"
                    % (self.me, marker(pull["base"]["ref"], sha)),
        })
        entry["covers"] = review["id"]
        self.actions.append("Approved %s." % name)
        self.save()
        return "ready", "Approved. " + summary

    def withdraw(self, repo, pull, entry, discussion):
        """Dismisses the approvals this script gave, and no other review. Returns the discussion after that."""
        approvals = [r for r in discussion.script_reviews() if r["state"] == "APPROVED"]
        if not approvals:
            return discussion
        name = "%s#%d" % (repo, pull["number"])
        if self.dry_run:
            self.actions.append("Would withdraw the approval of %s." % name)
            return discussion
        for review in approvals:
            # Saved first, so that a request that only seems to fail does not look like a dismissal by a person.
            entry["withdrawn"] = sorted(set(entry.get("withdrawn", [])) | {review["id"]})
            self.save()
            self.github.write("PUT", repo, "pulls/%d/reviews/%d/dismissals" % (pull["number"], review["id"]), {
                "message": "This approval no longer fits the pull request, so an AI (Claude) withdrew it on behalf of "
                           "`@%s`." % self.me,
                "event": "DISMISS",
            })
        self.actions.append("Withdrew the approval of %s." % name)
        return Discussion(self.github, repo, pull["number"], self.me)

    def summary(self):
        counts = [(len(self.groups["ready"]), "ready to merge"), (len(self.groups["you"]), "need you"),
                  (len(self.groups["waiting"]), "waiting"), (len(self.groups["deferred"]), "not reviewed yet"),
                  (len(self.errors), "failed")]
        return "%s, cost $%.2f" % (", ".join("%d %s" % c for c in counts), self.cost)

    def report(self):
        parts = ["# Pull Request Reviews, %s%s" % (datetime.datetime.now().strftime("%Y-%m-%d %H:%M"),
                                                 " (Dry Run)" if self.dry_run else ""), self.summary() + "."]
        for title, lines in (("Ready to Merge", self.groups["ready"]), ("Needs Your Decision", self.groups["you"]),
                             ("Failed", ["- " + e for e in self.errors]), ("Waiting", self.groups["waiting"]),
                             ("Not Reviewed Yet", self.groups["deferred"]),
                             ("Done in This Run", ["- " + a for a in self.actions])):
            if lines:
                parts.append("## %s\n\n%s" % (title, "\n".join(lines)))
        if self.comments:
            parts.append("## Comments a Real Run Would Post")
            parts += ["### %s\n\n%s" % comment for comment in self.comments]
        return "\n\n".join(parts) + "\n"


def unreviewed(reason):
    return {"reviewed_everything": False, "suspicious": False, "suspicious_reason": "", "needs_human": True,
            "needs_human_reason": reason, "summary": "", "findings": [], "unreviewed": True}


def plain(text):
    """Text from other people or Claude for the report."""
    return tame(text)


def parse_options(argv):
    parser = argparse.ArgumentParser(description="Reviews other people's pull requests, and never merges.")
    parser.add_argument("--dry-run", action="store_true", help="Change nothing on GitHub.")
    parser.add_argument("--since", help="Also take pull requests updated since YYYY-MM-DD.")
    parser.add_argument("--pr", help="Review only owner/repo#N.")
    parser.add_argument("--report", help="Write the report to this file.")
    options = parser.parse_args(argv)
    if options.since:
        try:
            datetime.datetime.strptime(options.since, "%Y-%m-%d")
        except ValueError:
            parser.error("--since must be YYYY-MM-DD.")
    if options.pr:
        match = re.fullmatch(r"([^/#\s]+/[^/#\s]+)#(\d+)", options.pr)
        if not match:
            parser.error("--pr must be owner/repo#N.")
        options.pr = (match.group(1), int(match.group(2)))
    return options


def main(argv):
    options = parse_options(argv)
    try:
        sweep = Sweep(options)
        if options.pr and options.pr[0] not in sweep.repos:
            raise Failure("%s is not in projects.yml." % options.pr[0])
        sweep.run()
    except Failure as error:
        print(error.args[0], file=sys.stderr)
        return 1
    if options.report:
        with open(options.report, "w", encoding="utf-8") as f:
            f.write(sweep.report())
    for error in sweep.errors:
        print(error, file=sys.stderr)
    if sweep.changed or sweep.errors:
        print(sweep.summary())
    return 1 if sweep.errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
