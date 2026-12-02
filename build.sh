#!/bin/sh
# Build Clawd Notch, put it in /Applications, and (re)start it.
set -e
cd "$(dirname "$0")"
# shortcut: this Mac's Command Line Tools pair a Swift 6.3 compiler with a macOS 27 SDK it can't read, and SwiftPM
# crashes on launch; so call swiftc on the 26.5 SDK directly. Switch to `swift build` once the tools are updated.
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
mkdir -p .build
xcrun swiftc -O -target arm64-apple-macos14.0 -sdk "$sdk" Sources/ClawdNotch/*.swift -o .build/ClawdNotch
[ "$1" = "--no-install" ] && exit 0
(cd phone && npm run build --silent)  # the phone page, served by the app over Tailscale
app=/Applications/ClawdNotch.app
pkill -x ClawdNotch || true
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/ClawdNotch "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
cp AppIcon.icns "$app/Contents/Resources/"
cp -R phone/dist "$app/Contents/Resources/phone"
codesign --force --sign - "$app"
open "$app"
