#!/usr/bin/env python3
"""Summarize what changed in the GitHub profile README, for the commit message of update-profile.sh.

Usage: python3 -I update-profile-changes.py [--subject] [OLD [NEW]]

Run it in the profile checkout. Compares README.md and projects.json in the Git revision OLD (default HEAD) with
those in the revision NEW, or with the working tree when NEW is omitted. Prints the total of the listed stars and the
contributions in the last year when they changed, each changed star and contributor count, and the projects added,
removed, and excluded. Prints nothing when none of that changed.

With --subject, prints instead a one-line commit subject, such as "Add frontrun-js and 5 more projects, exclude
frontrun-lage-poc; stars at 49,270 (+10)." or "Update stars to 49,270 (+10).". It prints nothing when the README's
projects, stars, and contributors did not change.
"""

import json
import re
import subprocess
import sys

LINK = re.compile(r"\[[^\]]+\]\(https://github\.com/([^/)\s]+/[^/)\s]+)\)(?: \(([\d,]+) stars?, ([\d,]+) contributors?\))?")
CONTRIBUTIONS = re.compile(r'alt="([\d,]+) contributions')


def read(rev, path):
    if rev is None:
        with open(path) as f:
            return f.read()
    return subprocess.run(["git", "show", "%s:%s" % (rev, path)], check=True, capture_output=True, text=True).stdout


def number(text):
    return int(text.replace(",", ""))


def parse(rev):
    """Returns the README's repositories with their (stars, contributors), or None, its contributions, and exclusions."""
    readme = read(rev, "README.md")
    repos = {}
    for name, stars, contributors in LINK.findall(readme):
        counts = (number(stars), number(contributors)) if stars else None
        repos.setdefault(name.lower(), (name, counts))
    contributions = CONTRIBUTIONS.search(readme)
    exclude = json.loads(read(rev, "projects.json")).get("exclude", {})
    return repos, number(contributions.group(1)) if contributions else None, {k.lower(): k for k in exclude}


def change(before, after):
    return "{:,} to {:,} ({:+,})".format(before, after, after - before)


def short(name):
    return name.split("/")[-1]


def names(title, items):
    return ["%s: %s." % (title, ", ".join(short(n) for n in items))] if items else []


def counts(title, index, old, new, total):
    """Lists the changes of the star (index 0) or contributor (index 1) counts, largest first."""
    rows = []
    for key, (name, after) in new.items():
        before = old.get(key, (name, None))[1]
        if before and after and before[index] != after[index]:
            rows.append((before[index] - after[index], "- %s: %s." % (short(name), change(before[index], after[index]))))
        elif after and not before and index == 0:
            rows.append((-after[index], "- %s: {:,}, newly counted.".format(after[index]) % short(name)))
    for key, (name, before) in old.items():
        if before and index == 0 and not new.get(key, (name, None))[1]:
            rows.append((before[index], "- %s: {:,}, no longer counted.".format(before[index]) % short(name)))
    if not rows:
        return []
    header = "%s:" % title
    if total:
        before, after = (sum(c[index] for _, c in repos.values() if c) for repos in (old, new))
        header = "%s: %s." % (title, change(before, after)) if before != after else header
    return [header] + [line for _, line in sorted(rows)]


def phrase(verb, items):
    """Names up to two projects, or the first and a count of the others."""
    items = [short(n) for n in items]
    if len(items) <= 2:
        return "%s %s" % (verb, " and ".join(items))
    return "%s %s and %d more projects" % (verb, items[0], len(items) - 1)


def subject(old, new, old_exclude, new_exclude):
    """Returns a commit subject of at most 72 characters, or "" when no project, star, or contributor count changed."""
    before, after = (sum(c[0] for _, c in repos.values() if c) for repos in (old, new))
    stars = "stars at {:,} ({:+,})".format(after, after - before) if before != after else ""
    parts = []
    for verb, items in (
        ("add", [new[k][0] for k in new if k not in old]),
        ("remove", [old[k][0] for k in old if k not in new]),
        ("exclude", [new_exclude[k] for k in new_exclude if k not in old_exclude]),
    ):
        if items:
            parts.append(phrase(verb, items))
    if parts:
        text = ", ".join(parts)
        text = text[0].upper() + text[1:]
        with_stars = "%s; %s." % (text, stars) if stars else ""
        return with_stars if with_stars and len(with_stars) <= 72 else text + "."
    if stars:
        return "Update %s." % stars.replace("stars at", "stars to")
    if counts("Contributors", 1, old, new, total=False):
        return "Update contributors."
    return ""


def main():
    args = sys.argv[1:]
    want_subject = "--subject" in args
    args = [a for a in args if a != "--subject"]
    old_rev = args[0] if args else "HEAD"
    new_rev = args[1] if len(args) > 1 else None
    old, old_contributions, old_exclude = parse(old_rev)
    new, new_contributions, new_exclude = parse(new_rev)

    if want_subject:
        line = subject(old, new, old_exclude, new_exclude)
        if line:
            print(line)
        return

    lines = counts("Stars", 0, old, new, total=True)
    if old_contributions is not None and new_contributions is not None and old_contributions != new_contributions:
        lines.append("Contributions in the last year: %s." % change(old_contributions, new_contributions))
    lines += counts("Contributors", 1, old, new, total=False)
    lines += names("Added", [new[k][0] for k in new if k not in old])
    lines += names("Removed", [old[k][0] for k in old if k not in new])
    lines += names("Excluded", [new_exclude[k] for k in new_exclude if k not in old_exclude])
    if lines:
        print("\n".join(lines))


if __name__ == "__main__":
    main()
