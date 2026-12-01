# Invictus (app)

A personal iOS companion app, SwiftUI and SwiftData, iOS 26 and later. This repository holds the app's code only: no server address, tokens or personal data, and CI fails if any appear (`scripts/privacy-check.sh`).

## Build
The Xcode project is generated, not committed:

    brew install xcodegen
    xcodegen generate
    open Invictus.xcodeproj

Every push to `main` runs the tests on a simulator, builds an unsigned `Invictus.ipa` on a macOS runner and publishes it as a release.

## Install with SideStore
Add this source in SideStore, then install Invictus from it:

    https://github.com/akashrstn/invictus-app/releases/latest/download/source.json

SideStore signs the app with your own Apple ID. Or download `Invictus.ipa` from the latest release and install it over a cable.
