#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
group="${1:-all}"
test_filter=()
case "$group" in
    memory) test_filter+=("-only-testing:StudioTests/StudioTests/testLowMemoryKeepsCompositionAndAvoidsLargeDownload") ;;
    cafe) test_filter+=("-only-testing:StudioTests/StudioTests/testCafeSceneMatchesText") ;;
    z) test_filter+=("-only-testing:StudioTests/StudioTests/testZPhotoBodyFromInstallToImage") ;;
    portrait) test_filter+=("-only-testing:StudioTests/StudioTests/testClosePortraitKeepsOriginalGlasses") ;;
    suite) test_filter+=("-skip-testing:StudioTests/StudioTests/testCafeSceneMatchesText" "-skip-testing:StudioTests/StudioTests/testZPhotoBodyFromInstallToImage" "-skip-testing:StudioTests/StudioTests/testClosePortraitKeepsOriginalGlasses") ;;
    all) ;;
    *) exit 2 ;;
esac
output="output/validation-$group"
bundle="$RUNNER_TEMP/ArisaTests-$group.xcresult"
device="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
items = json.load(sys.stdin)["devices"]
versions=sorted((r for r in items if ".iOS-" in r), key=lambda r: tuple(int(s) for s in r.split("iOS-")[1].split("-") if s.isdigit()), reverse=True)
print(next(d["udid"] for r in versions for d in items[r] if d["isAvailable"] and d["name"].startswith("iPhone")))
')"
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b
set +e
xcodebuild -project ArisaImagem.xcodeproj -scheme ArisaImagem -configuration Debug \
    -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO \
    CODE_SIGNING_ALLOWED=NO -derivedDataPath "$PWD/.ios-build" \
    -resultBundlePath "$bundle" ${test_filter[@]+"${test_filter[@]}"} test
test_status=$?
set -e
mkdir -p "$output"
app_data="$(xcrun simctl get_app_container "$device" br.com.arisa.imagem data || true)"
if [[ -n "$app_data" && -d "$app_data/Documents/ArisaValidacao" ]]; then
    find "$app_data/Documents/ArisaValidacao" -name '*.png' -exec cp {} "$output/" \;
fi
if [[ -d "$bundle" ]]; then
    xcrun xcresulttool get test-results summary --path "$bundle" --compact > "$output"/results.json
    if [[ -z "$(find "$output" -name '*.png' -print -quit)" ]]; then
        xcrun xcresulttool export attachments --path "$bundle" --output-path "$output"/attachments
    fi
fi
if [[ "$test_status" != 0 && -d "$bundle" ]]; then
    xcrun xcresulttool export diagnostics --path "$bundle" --output-path "$RUNNER_TEMP/arisa-diagnostics-$group" || true
    if [[ -d "$RUNNER_TEMP/arisa-diagnostics-$group" ]]; then
        find "$RUNNER_TEMP/arisa-diagnostics-$group" -name 'ArisaImagem*.ips' -exec cp {} "$output/" \;
    fi
fi
exit "$test_status"
