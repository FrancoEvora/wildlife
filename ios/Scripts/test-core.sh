#!/bin/bash
set -euo pipefail

# Run from ios/. Pure model tests need no simulator or signing account.
wildlife_test_dir="$(mktemp -d "${TMPDIR:-/tmp}/wildlife-tests.XXXXXX")"
trap 'rm -rf "$wildlife_test_dir"' EXIT

swiftc SELVA/Core.swift Tests/main.swift -o "$wildlife_test_dir/session"
"$wildlife_test_dir/session"

swiftc -D WILDLIFE_CORE_TESTS SELVA/CameraControl.swift Tests/Camera/main.swift -o "$wildlife_test_dir/camera"
"$wildlife_test_dir/camera"

swiftc SELVA/FieldCore.swift Tests/Field/main.swift -o "$wildlife_test_dir/field"
"$wildlife_test_dir/field"

swiftc SELVA/ImageMetrics.swift Tests/ImageMetrics/main.swift -o "$wildlife_test_dir/image-metrics"
"$wildlife_test_dir/image-metrics"
