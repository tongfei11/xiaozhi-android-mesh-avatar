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
"$task_flutter" build apk --debug
