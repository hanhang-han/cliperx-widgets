#!/bin/bash
set -euo pipefail
widget_repo="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d /tmp/cliperx-native-model.XXXXXX)"
trap 'rm -rf "$test_root"' EXIT
xcrun swiftc -parse-as-library -module-cache-path "$test_root/module-cache" \
  "$widget_repo/host/WorkshopContract.swift" \
  "$widget_repo/tests/native-model-request-smoke.swift" -o "$test_root/model-smoke"
"$test_root/model-smoke" "$widget_repo/tests/model-request-fixtures.json"
