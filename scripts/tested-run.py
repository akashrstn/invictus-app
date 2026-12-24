#!/usr/bin/env python3
"""Has a full run on a branch already passed with exactly the files of this commit?

Prints `run=<run id>` for $GITHUB_OUTPUT, or `run=` when there is none. The files are compared by
git tree, so a single different byte anywhere means no. Any error also means no: main then tests.
"""
import json
import os
import subprocess
import sys

REPO = os.environ["GITHUB_REPOSITORY"]


def api(path):
    return json.loads(subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}"], text=True))


def tree(sha):
    return api(f"git/commits/{sha}")["tree"]["sha"]


def main():
    wanted = tree(os.environ["GITHUB_SHA"])
    # Pushes only: a manual run may have been one test.
    runs = api("actions/workflows/build.yml/runs?status=success&event=push&per_page=20")["workflow_runs"]
    for run in runs:
        # A run on main may itself have skipped the tests; a branch run never does.
        if run["head_branch"] != "main" and run["head_repository"]["full_name"] == REPO and tree(run["head_sha"]) == wanted:
            print(f"same files passed in run {run['id']} ({run['head_branch']})", file=sys.stderr)
            return run["id"]
    print("these files have not been tested yet", file=sys.stderr)
    return ""


if __name__ == "__main__":
    try:
        found = main()
    except Exception as error:  # noqa: BLE001
        print(f"could not check: {error}", file=sys.stderr)
        found = ""
    print(f"run={found}")
