#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" == "--integration" ]]; then
  variants="$(scripts/fixture.sh)"
  export PN_VARIANTS="$PWD/$variants"
  export PN_INTEGRATION=1 PN_SAMPLE="$PWD/.build/sample"
fi
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [[ -f "$plugins/libTestingMacros.dylib" ]]; then
  swift test --disable-xctest -Xswiftc -plugin-path -Xswiftc "$plugins"
else
  swift test
fi
