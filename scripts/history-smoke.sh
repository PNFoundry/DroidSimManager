#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release -Xswiftc -DPN_HISTORY_TEST --product Manager
bin="$(swift build -c release --show-bin-path)"
: > .build/history-result.txt
"$bin/Manager" -AppleLanguages '(ru)' &
pid=$!
SECONDS=0
while kill -0 "$pid" 2>/dev/null; do
  if (( SECONDS > 75 )); then kill -TERM "$pid"; exit 1; fi
  sleep 1
done
wait "$pid"
cat .build/history-result.txt
grep -q "PASS" .build/history-result.txt
