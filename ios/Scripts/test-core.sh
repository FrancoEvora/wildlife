#!/bin/bash
set -euo pipefail

# Run from ios/. Pure model tests need no simulator or signing account.
wildlife_test_dir="$(mktemp -d "${TMPDIR:-/tmp}/wildlife-tests.XXXXXX")"
trap 'rm -rf "$wildlife_test_dir"' EXIT

swiftc SELVA/Core.swift Tests/main.swift -o "$wildlife_test_dir/session"
"$wildlife_test_dir/session"

swiftc -D WILDLIFE_CORE_TESTS SELVA/CameraControl.swift Tests/Camera/main.swift -o "$wildlife_test_dir/camera"
"$wildlife_test_dir/camera"

swiftc -D WILDLIFE_CORE_TESTS SELVA/Core.swift SELVA/CameraControl.swift SELVA/PhotoPreviewCore.swift Tests/PhotoPreview/main.swift -o "$wildlife_test_dir/photo-preview"
"$wildlife_test_dir/photo-preview"

swiftc SELVA/FieldMediaCore.swift SELVA/FieldCore.swift Tests/Field/main.swift -o "$wildlife_test_dir/field"
"$wildlife_test_dir/field"

swiftc SELVA/FieldMediaCore.swift SELVA/FieldCore.swift SELVA/TrailGuidance.swift Tests/TrailGuidance/main.swift -o "$wildlife_test_dir/trail-guidance"
"$wildlife_test_dir/trail-guidance"

swiftc SELVA/FieldMediaCore.swift Tests/FieldMedia/main.swift -o "$wildlife_test_dir/field-media"
"$wildlife_test_dir/field-media"

swiftc SELVA/ImageMetrics.swift Tests/ImageMetrics/main.swift -o "$wildlife_test_dir/image-metrics"
"$wildlife_test_dir/image-metrics"
