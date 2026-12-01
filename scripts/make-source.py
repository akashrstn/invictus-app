#!/usr/bin/env python3
"""Print an AltStore/SideStore source for one build: make-source.py <version> <ipa> <owner/repo>"""
import json, os, sys, datetime

version, ipa, repo = sys.argv[1:4]
base = f"https://github.com/{repo}"
download = f"{base}/releases/download/v{version}/Invictus.ipa"
size = os.path.getsize(ipa)
date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
icon = f"https://raw.githubusercontent.com/{repo}/main/Assets/icon.png"
bundle = "io.github.akashrstn.invictus"
desc = "Invictus companion app."
notes = f"Build {version}."
print(json.dumps({
    "name": "Invictus",
    "identifier": bundle + ".source",
    "sourceURL": f"{base}/releases/latest/download/source.json",
    "apps": [{
        "name": "Invictus",
        "bundleIdentifier": bundle,
        "developerName": "Invictus",
        "subtitle": "Companion app",
        "localizedDescription": desc,
        "iconURL": icon,
        "tintColor": "E8175D",
        "versions": [{
            "version": version, "date": date, "localizedDescription": notes,
            "downloadURL": download, "size": size, "minOSVersion": "26.0",
        }],
        # Older source readers look for these at the app level.
        "version": version, "versionDate": date, "versionDescription": notes,
        "downloadURL": download, "size": size,
    }],
    "news": [],
}, indent=2))
