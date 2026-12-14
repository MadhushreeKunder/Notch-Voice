#!/bin/zsh
# Builds NotchVoice.app (release) with its Info.plist and an ad-hoc signature.
# macOS permissions (Microphone, Speech, Accessibility, Automation) require a real app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
APP=build/NotchVoice.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/NotchVoice" "$APP/Contents/MacOS/NotchVoice"
cp Resources/Info.plist "$APP/Contents/Info.plist"
xattr -cr "$APP"  # codesign rejects Finder/provenance xattrs
codesign --force --sign - "$APP"
echo "Built $APP — run: open $APP"
