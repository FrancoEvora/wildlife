#!/bin/bash
# Preserve requested capabilities for the user's signing tool. This local ad-hoc
# signature is NOT an Apple distribution signature or a provisioning profile.
set -euo pipefail
RITMO_APP_PATH=${1:?Usage: prepare-sideload.sh path/to/Ritmo.app}
RITMO_SOURCE_ROOT=$(cd "$(dirname "$0")/.." && pwd)
RITMO_WATCH_PATH="$RITMO_APP_PATH/Watch/RitmoWatch.app"
test -d "$RITMO_WATCH_PATH"

# Sign nested code first, then the containing app. Both need HealthKit.
/usr/bin/codesign --force --sign - --timestamp=none --generate-entitlement-der \
  --entitlements "$RITMO_SOURCE_ROOT/RitmoWatch/RitmoWatch.entitlements" "$RITMO_WATCH_PATH"
/usr/bin/codesign --force --sign - --timestamp=none --generate-entitlement-der \
  --entitlements "$RITMO_SOURCE_ROOT/Ritmo/Ritmo.entitlements" "$RITMO_APP_PATH"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$RITMO_APP_PATH"

python3 - "$RITMO_APP_PATH" "$RITMO_WATCH_PATH" <<'PY'
import plistlib
import subprocess
import sys
from pathlib import Path

for bundle in sys.argv[1:]:
    result = subprocess.run(
        ['/usr/bin/codesign', '--display', '--entitlements', ':-', bundle],
        check=True, capture_output=True,
    )
    entitlements = plistlib.loads(result.stdout)
    assert entitlements.get('com.apple.developer.healthkit') is True, bundle
    assert not (Path(bundle) / 'embedded.mobileprovision').exists()
    print(f'{Path(bundle).name}: entitlement HealthKit presente na assinatura preparatória.')
print('IPA requer nova assinatura com perfil Apple compatível antes da instalação.')
PY
