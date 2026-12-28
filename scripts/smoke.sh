#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/host-fixture.sh
variants="$(PN_COMPARE=1 scripts/fixture.sh)"
export PN_VARIANTS="$PWD/$variants"
swift build -c release -Xswiftc -DPN_UI_TEST --product Manager
bin="$(swift build -c release --show-bin-path)"
: > .build/shutdown.txt
: > .build/smoke-results.txt
"$bin/Manager" &
pid=$!
SECONDS=0
while kill -0 "$pid" 2>/dev/null; do
  if (( SECONDS > 120 )); then kill -TERM "$pid"; exit 1; fi
  ps -o pid,rss,%cpu,etime,comm -p "$pid" || true
  sleep 1
done
wait "$pid"
cat .build/smoke-results.txt
grep -q "PASS quit requested" .build/smoke-results.txt
grep -q "PASS shutdown" .build/shutdown.txt
