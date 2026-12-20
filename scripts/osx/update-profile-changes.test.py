#!/usr/bin/env python3
"""Tests update-profile-changes.py --subject in a temporary Git repository.

Usage: python3 -I update-profile-changes.test.py
"""

import os
import subprocess
import tempfile
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "update-profile-changes.py")


def readme(*entries):
    return "\n".join(
        "- [%s](https://github.com/o/%s)%s - x." % (n, n, " (%s stars, 1 contributors)" % s if s else "") for n, s in entries
    ) + "\n"


class Subject(unittest.TestCase):
    def subject(self, before, after, exclude_after=()):
        with tempfile.TemporaryDirectory() as repo:
            def commit(entries, exclude):
                with open(os.path.join(repo, "README.md"), "w") as f:
                    f.write(readme(*entries))
                with open(os.path.join(repo, "projects.json"), "w") as f:
                    f.write('{"exclude": {%s}}' % ", ".join('"o/%s": "r"' % e for e in exclude))
                subprocess.run(["git", "add", "-A"], cwd=repo, check=True)
                subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false",
                                "commit", "-q", "--allow-empty", "-m", "x"], cwd=repo, check=True)
            subprocess.run(["git", "init", "-q"], cwd=repo, check=True)
            commit(before, [])
            commit(after, exclude_after)
            return subprocess.run(["python3", "-I", SCRIPT, "--subject", "HEAD~1", "HEAD"], cwd=repo, check=True,
                                  capture_output=True, text=True).stdout.strip()

    def test_added_projects_with_stars(self):
        self.assertEqual(self.subject([("a", 5)], [("a", 7), ("b", None), ("c", None), ("d", None)]),
                         "Add b and 2 more projects; stars at 7 (+2).")

    def test_added_and_excluded(self):
        self.assertEqual(self.subject([("a", 5)], [("a", 5), ("b", None)], ["z"]), "Add b, exclude z.")

    def test_removed_pair(self):
        self.assertEqual(self.subject([("a", 5), ("b", None), ("c", None)], [("a", 5)]), "Remove b and c.")

    def test_stars_only(self):
        self.assertEqual(self.subject([("a", 5)], [("a", 9)]), "Update stars to 9 (+4).")

    def test_nothing_changed(self):
        self.assertEqual(self.subject([("a", 5)], [("a", 5)]), "")


if __name__ == "__main__":
    unittest.main()
