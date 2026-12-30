#!/bin/bash
# Verify a local 0.5.13 build without activating the manager, a client grant or the Android CLI.
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/PN DroidSim Manager 0.5.13.app"
helper="$app/Contents/Helpers/DroidSimMCP"
manager="$app/Contents/MacOS/Manager"
codesign --verify --deep --strict "$app"
codesign --verify --strict "$helper"
plutil -lint "$app/Contents/Info.plist"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = 0.5.13
test "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" = 26
test "$(plutil -extract PNReleaseChannel raw "$app/Contents/Info.plist")" = beta
cmp LICENSE "$app/Contents/Resources/LICENSE"
cmp THIRD_PARTY_NOTICES.md "$app/Contents/Resources/THIRD_PARTY_NOTICES.md"
for executable in "$helper" "$manager"; do
  test "$(lipo -archs "$executable")" = arm64
  if grep -aE 'PN_VARIANTS|storage058|library-mac057|PN_AGENT_RUN|agentSmoke|historyCheck|mockInstallation|pn-install-|history-result.txt' "$executable" >/dev/null; then
    echo "Unexpected test hook in $executable" >&2
    exit 1
  fi
done
python3 - "$helper" <<'PY'
import json, subprocess, sys
def request(method, rid=None, **params):
    result = dict(jsonrpc="2.0", method=method, params=params)
    if rid is not None:
        result["id"] = rid
    return json.dumps(result).encode()

lines = [
    b"invalid",
    b"x"*33000,
    request("tools/list",1),
    request("initialize",2,protocolVersion="2025-11-25",capabilities={},clientInfo={"name":"packaging","version":"1"}),
    request("notifications/initialized"),
    request("tools/list",3),
    request("tools/call",4,name="apps_list",arguments={}),
    request("tools/call",5,name="shell",arguments={}),
    request("ping","ready")
]
output = subprocess.run([sys.argv[1]],input=b"\n".join(lines)+b"\n",stdout=subprocess.PIPE,timeout=10,check=True)
bad,large,early,init,listing,denied,unknown,pong=map(json.loads,output.stdout.splitlines())
assert [r["error"]["code"] for r in (bad,large,early)] == [-32700,-32600,-32002]
assert init["result"]["serverInfo"]["version"]=="0.5.13"
assert len({tool["name"] for tool in listing["result"]["tools"]})==27
assert denied["result"]["isError"] and unknown["error"]["code"]==-32602
assert pong=={"jsonrpc":"2.0","id":"ready","result":{}}
print("PASS signed app, bundled helper, stdio framing, 27 tools, no implicit access")
PY
shasum -a 256 dist/PN-DroidSim-0.5.13-arm64.dmg
