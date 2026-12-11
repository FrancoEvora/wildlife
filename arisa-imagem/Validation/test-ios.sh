#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
device="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
items = json.load(sys.stdin)["devices"]
versions=sorted((r for r in items if ".iOS-" in r), key=lambda r: tuple(int(s) for s in r.split("iOS-")[1].split("-") if s.isdigit()), reverse=True)
print(next(d["udid"] for r in versions for d in items[r] if d["isAvailable"] and d["name"].startswith("iPhone")))
')"
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b
xcodebuild -project ArisaImagem.xcodeproj -scheme ArisaImagem -configuration Debug \
    -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO \
    CODE_SIGNING_ALLOWED=NO -derivedDataPath "$PWD/.ios-build" \
    -resultBundlePath "$RUNNER_TEMP/ArisaTests.xcresult" test
xcrun xcresulttool export attachments --path "$RUNNER_TEMP/ArisaTests.xcresult" --output-path output/validation
xcrun xcresulttool get test-results summary --path "$RUNNER_TEMP/ArisaTests.xcresult" --compact > output/validation/results.json
