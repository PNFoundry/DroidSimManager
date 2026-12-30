#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
variants="$(PN_COMPARE=1 scripts/fixture.sh)"
scripts/media-fixture.sh
scripts/host-fixture.sh
kit="PN-DroidSim-0.5.13-TestKit"
stage="$(mktemp -d .build/testkit.XXXXXX)"
mkdir -p "$stage/$kit/APK" "$stage/$kit/Media/Alarms" "$stage/$kit/Negative"
cp ".build/sample/PN Тест & Demo.apk" "$stage/$kit/APK/Counter-1.0.apk"
cp "$variants/newer.apk" "$stage/$kit/APK/Counter-2.0.apk"
cp "$variants/noLauncher.apk" "$stage/$kit/Negative/"
cp .build/host/HostProbe.apk .build/media/MediaProbe.apk "$stage/$kit/APK/"
cp Fixture/PN-Test.mp4 "$stage/$kit/Media/"
cp .build/PN.iconset/icon_256x256.png "$stage/$kit/Media/PN.png"
printf 'PN synthetic manual transfer test\n' > "$stage/$kit/Note.txt"
cp docs/INSTALL.txt "$stage/$kit/"
# The standalone kit has no repository navigation or source tree.
for lang in ru en; do
  readme="README.$lang.md"
  if [[ "$lang" == ru ]]; then readme="README.md"; fi
  sed '/<!-- docs-nav -->/d' "docs/$lang/BETA_0.5.13.md" > "$stage/$kit/$readme"
  sed '/<!-- docs-nav -->/d' "docs/$lang/BETA_0.5.4.md" > "$stage/$kit/BETA_0.5.4.$lang.md"
done
python3 - "$stage/$kit/Media/Alarms/PN-test.wav" <<'PY'
import math, struct, sys, wave
with wave.open(sys.argv[1], "wb") as f:
    f.setparams((1,2,16000,0,"NONE",""))
    f.writeframes(b''.join(struct.pack("<h",int(2300*math.sin(math.pi*i/16000)**2*math.sin(2*math.pi*520*i/16000))) for i in range(16000)))
PY
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
signer="${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/${BUILD_TOOLS:-36.1.0}/apksigner"
for apk in "$stage/$kit/"{APK,Negative}/*.apk; do
  "$signer" verify "$apk"
  echo "PASS signature ${apk##*/}"
done
(cd "$stage"; zip -qr "$kit.zip" "$kit")
unzip -t "$stage/$kit.zip"
mv -f "$stage/$kit.zip" "dist/$kit.zip"
(cd dist; shasum -a 256 "$kit.zip" > "$kit.zip.sha256")
