#!/usr/bin/env python3
"""Set each tracked file's modified time to its last commit time.

A fresh checkout stamps every file with the current time, so Xcode would recompile everything even
with yesterday's build products restored from the cache. With commit times, only files changed since
the cached build are newer than their build products. Needs the full history (fetch-depth: 0).
"""
import os
import subprocess

log = subprocess.run(["git", "log", "--pretty=format:%x00%ct", "--name-only"],
                     capture_output=True, text=True, check=True).stdout
seen, stamp, n = set(), None, 0
for line in log.splitlines():
    if line.startswith("\0"):
        stamp = int(line[1:])
        continue
    if line and line not in seen and stamp is not None and os.path.isfile(line):
        seen.add(line)
        os.utime(line, (stamp, stamp))
        n += 1
print(f"restore-mtimes: {n} files set to their last commit time")
