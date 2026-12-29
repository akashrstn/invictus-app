"""Print a SideStore source for one build: make-source.py <version> <ipa> <owner/repo>"""
import datetime, json, os, sys

version, ipa, repo = sys.argv[1:4]
release = f"https://github.com/{repo}/releases/download/earshot-{version}"
bundle = "io.github.akashrstn.earshot"
print(json.dumps({
    "name": "Buds (test build)",
    "identifier": bundle + ".source",
    "sourceURL": f"https://github.com/{repo}/releases/download/earshot-source/source.json",
    "apps": [{
        "name": "Buds",
        "bundleIdentifier": bundle,
        "developerName": "HellzYeahh, bdupreez and contributors",
        "localizedDescription": "Controls for Bose QC Ultra Earbuds: modes, battery for each earbud and the case, touch off, Back to phone, Control Centre and widgets. Built on Earshot for iOS (MIT).",
        "iconURL": "https://raw.githubusercontent.com/akashrstn/invictus-app/claude/project-thread-x6rtdz/assets/buds-icon.png",
        "versions": [{
            "version": version,
            "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": f"Build {version}.",
            "downloadURL": f"{release}/Buds.ipa",
            "size": os.path.getsize(ipa),
            "minOSVersion": "17.0",
        }],
    }],
    "news": [],
}, indent=2))
