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
        "localizedDescription": "Bose earbud controls. Built from bdupreez/earshot-ios (MIT) with our own changes.",
        "iconURL": "https://raw.githubusercontent.com/bdupreez/earshot-ios/e1609320cc4a2872b124b5cd62b2e35491523e87/ios/Earshot/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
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
