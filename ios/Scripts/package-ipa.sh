#!/bin/bash
set -euo pipefail

# Run from ios/. Both Codemagic and GitHub use the same package contract.
wildlife_app="build/Build/Products/Release-iphoneos/SELVA.app"
test -d "$wildlife_app"
test -s "$wildlife_app/SELVA"
test -s "$wildlife_app/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$wildlife_app/Info.plist"

wildlife_stage="$(mktemp -d "${TMPDIR:-/tmp}/wildlife-package.XXXXXX")"
trap 'rm -rf "$wildlife_stage"' EXIT
mkdir -p "$wildlife_stage/Payload"
ditto "$wildlife_app" "$wildlife_stage/Payload/SELVA.app"
wildlife_output="$PWD/build/Wildlife.ipa"
wildlife_zip="$PWD/build/Wildlife-unsigned.app.zip"
rm -f "$wildlife_output" "$wildlife_zip"
(cd "$wildlife_stage" && /usr/bin/zip -qry "$wildlife_output" Payload)
/usr/bin/unzip -tq "$wildlife_output"
ditto -c -k --sequesterRsrc --keepParent "$wildlife_app" "$wildlife_zip"
test -s "$wildlife_output"
ls -lh "$wildlife_output" "$wildlife_zip"
