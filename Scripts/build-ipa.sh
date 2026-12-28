#!/usr/bin/env bash
# Builds Ephyra-unsigned.ipa for devices. For CI on macOS; needs xcodegen.
# Usage: Scripts/build-ipa.sh [version build]. Without them, the IPA has the version in App/Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate
xcodebuild build \
    -project Ephyra.xcodeproj \
    -scheme Ephyra \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO

app=build/Build/Products/Release-iphoneos/Ephyra.app
info=$app/Info.plist
if [ $# -gt 0 ]; then
    plutil -replace CFBundleShortVersionString -string "$1" "$info"
    plutil -replace CFBundleVersion -string "$2" "$info"
fi
# Without this key music would stop when the device locks.
test "$(plutil -extract UIBackgroundModes.0 raw "$info")" = audio
# Without this name iOS would show a blank icon.
test "$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$info")" = AppIcon
echo "Built $(plutil -extract CFBundleShortVersionString raw "$info") with $(plutil -extract DTSDKName raw "$info")"

rm -rf Payload Ephyra-unsigned.ipa
mkdir Payload
cp -R "$app" Payload/
zip -qry Ephyra-unsigned.ipa Payload
rm -rf Payload
