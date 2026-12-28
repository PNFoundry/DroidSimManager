#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
unset PN_INTEGRATION PN_HOST_LIVE
scripts/host-fixture.sh
export PN_STATIC=1 PN_PROBE="$PWD/.build/host/HostProbe.apk"
scripts/test.sh
