#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Validation/prepare-z.sh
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
lipo "$app/ArisaImagem" -verify_arch arm64
test -f "$app/Horizonte.mlmodelc/coremldata.bin"
notices="$out/Payload/ArisaImagem.app/Acknowledgements"
mkdir -p "$notices"
test -s "$app/ZWeights.json"
cp .vendor/Mirage/LICENSE "$notices/Mirage-LICENSE.txt"
for checkout in "$build_dir"/SourcePackages/checkouts/*; do
    for notice in "$checkout"/LICENSE "$checkout"/LICENSE.* "$checkout"/NOTICE "$checkout"/NOTICE.*; do
        if [[ -f "$notice" ]]; then cp "$notice" "$notices/$(basename "$checkout")-$(basename "$notice").txt"; fi
    done
done
(cd "$out" && ditto -c -k --norsrc --keepParent Payload Arisa-Imagem-1.6.1.ipa)
unzip -tq "$out/Arisa-Imagem-1.6.1.ipa"
shasum -a 256 "$out/Arisa-Imagem-1.6.1.ipa"
