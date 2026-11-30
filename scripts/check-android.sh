#!/usr/bin/env bash
set -euo pipefail
task_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
task_flutter="${FLUTTER_BIN:-$task_root/.local/flutter/bin/flutter}"
if [[ ! -x "$task_flutter" ]]; then task_flutter="$(command -v flutter)"; fi
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$task_root/.local/android-sdk}}"
cd "$task_root/apps/xiaozhi_companion"
"$task_flutter" pub get
"$task_flutter" analyze
"$task_flutter" test --timeout 30s
"$task_flutter" build apk --release --target-platform android-arm64
python3 - "$PWD/build/app/outputs/flutter-apk/app-release.apk" <<'PY'
import sys,zipfile
with zipfile.ZipFile(sys.argv[1]) as package:
    abis={name.split('/')[1] for name in package.namelist() if name.startswith('lib/') and name.endswith('.so')}
assert abis == {'arm64-v8a'}, f'Unexpected packaged ABIs: {abis}'
print('Verified ARM64-only APK')
PY
