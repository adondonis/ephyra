#!/usr/bin/env bash
# Runs the UI tests on one simulator and saves the screenshots. For CI on macOS; run `xcodegen generate` first.
# Usage: Scripts/test-ui.sh <simulator name> <output name>
set -euo pipefail

device=$1
name=$2
runtime=com.apple.CoreSimulator.SimRuntime.iOS-26-5
timeout=${EPHYRA_SIMULATOR_TIMEOUT:-300}

find_simulator() {
    xcrun simctl list devices available -j |
        jq -r --arg runtime "$runtime" --arg device "$device" \
            '[.devices[$runtime][]? | select(.name == $device).udid][0] // empty'
}

# A fresh CI machine can take a while before it lists any simulators.
deadline=$((SECONDS + timeout))
until id=$(find_simulator) && [ -n "$id" ]; do
    if [ $SECONDS -ge $deadline ]; then
        echo "No simulator named '$device' for $runtime. Installed:" >&2
        xcrun simctl list >&2
        exit 1
    fi
    echo "Waiting for the '$device' simulator"
    sleep 5
done

# Only one simulator at a time, because CI machines have little memory.
xcrun simctl shutdown all
xcrun simctl bootstatus "$id" -b

mkdir -p build screenshots
status=0
xcodebuild test \
    -project Ephyra.xcodeproj \
    -scheme Ephyra \
    -destination "platform=iOS Simulator,id=$id" \
    -derivedDataPath build \
    -resultBundlePath "build/$name.xcresult" || status=$?

# Screenshots help most when a test failed, so export them either way.
xcrun xcresulttool export attachments --path "build/$name.xcresult" --output-path "screenshots/$name" ||
    echo "Could not export screenshots" >&2
exit $status
