#!/usr/bin/env bash
# Builds Ephyra-unsigned.ipa for devices. For CI on macOS; needs xcodegen.
# Usage: Scripts/build-ipa.sh [version build]. Without them, the IPA has the version in project.yml.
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
widgets=$app/PlugIns/EphyraWidgets.appex
for bundle in "$widgets" "$app"; do
    if [ $# -gt 0 ]; then
        plutil -replace CFBundleShortVersionString -string "$1" "$bundle/Info.plist"
        plutil -replace CFBundleVersion -string "$2" "$bundle/Info.plist"
    fi
    # Without a version iOS refuses to install the widgets.
    plutil -extract CFBundleShortVersionString raw "$bundle/Info.plist" > /dev/null
    plutil -extract CFBundleVersion raw "$bundle/Info.plist" > /dev/null
    # Without this the buttons of the widgets would open the app instead of only playing.
    test -d "$bundle/Metadata.appintents"
    # Not a real signature. It holds the entitlements, which AltStore and others read when they sign the app.
    codesign --force --sign - --entitlements App/Ephyra.entitlements "$bundle"
done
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
