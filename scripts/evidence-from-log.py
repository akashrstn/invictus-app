#!/usr/bin/env python3
"""Writes the screenshots printed in a CI log (EVIDENCE-BEGIN/END blocks) as JPEG files.

Usage: python3 scripts/evidence-from-log.py build.log out-folder
The log is the build job's log (gh api repos/<owner>/<repo>/actions/jobs/<id>/logs).
"""
import base64, os, re, sys

def main(log_path, out):
    os.makedirs(out, exist_ok=True)
    name, chunks, count = None, [], 0
    stamp = re.compile(r"^\S+Z ")  # GitHub prefixes each log line with a timestamp
    with open(log_path, encoding="utf-8", errors="replace") as handle:
        for raw in handle:
            line = stamp.sub("", raw.rstrip("\n"))
            if line.startswith("EVIDENCE-BEGIN "):
                name, chunks = line.split(" ", 1)[1].strip(), []
            elif line.startswith("EVIDENCE-END ") and name:
                safe = re.sub(r"[^A-Za-z0-9_.-]", "_", name)
                with open(os.path.join(out, safe + ".jpg"), "wb") as f:
                    f.write(base64.b64decode("".join(chunks)))
                count += 1
                name = None
            elif name:
                chunks.append(line.strip())
    print(f"{count} screenshots written to {out}")

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
