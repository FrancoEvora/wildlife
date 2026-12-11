#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate
build_dir="$PWD/.ios-build"
xcodebuild -project ArisaImagem.xcodeproj -scheme ArisaImagem -configuration Release \
    -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO \
    -derivedDataPath "$build_dir" build
app="$build_dir/Build/Products/Release-iphoneos/ArisaImagem.app"
out="$PWD/output"
mkdir -p "$out/Payload"
ditto "$app" "$out/Payload/ArisaImagem.app"
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = 'br.com.arisa.imagem'
test "$(plutil -extract CFBundleSupportedPlatforms.0 raw "$app/Info.plist")" = 'iPhoneOS'
lipo -verify_arch arm64 "$app/ArisaImagem"
test -f "$app/Horizonte.mlmodelc/coremldata.bin"
(cd "$out" && ditto -c -k --norsrc --keepParent Payload Arisa-Imagem-1.0.ipa)
unzip -tq "$out/Arisa-Imagem-1.0.ipa"
shasum -a 256 "$out/Arisa-Imagem-1.0.ipa"
