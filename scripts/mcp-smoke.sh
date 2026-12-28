#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PN_AGENT_RUN="$(uuidgen)"
dir=".build/mcp-$PN_AGENT_RUN"
mkdir -m 700 "$dir"
variants="$(scripts/fixture.sh)"
scripts/host-fixture.sh
scripts/media-fixture.sh
cp ".build/sample/PN Тест & Demo.apk" "$dir/1.apk"
cp .build/host/HostProbe.apk "$dir/2.apk"
cp "$variants/noLauncher.apk" "$dir/3.apk"
cp .build/media/MediaProbe.apk "$dir/4.apk"
swift build -Xswiftc -DPN_AGENT_TEST
bin="$(swift build --show-bin-path)"
python3 scripts/mcp-smoke.py "$bin" "$dir"
