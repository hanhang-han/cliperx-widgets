#!/bin/bash
set -euo pipefail
widget_repo="$(cd "$(dirname "$0")/.." && pwd)"
widget_tests="$(mktemp -d /tmp/cliperx-native-contract.XXXXXX)"
xcrun swiftc -parse-as-library -module-cache-path "$widget_tests/module-cache" \
  "$widget_repo/host/WorkshopContract.swift" "$widget_repo/tests/native-contract-smoke.swift" -o "$widget_tests/contract"
"$widget_tests/contract" "$widget_repo/tests/contract-fixtures.json"
