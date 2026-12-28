#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:/usr/bin:/bin"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
bt="$sdk/build-tools/${BUILD_TOOLS:-36.1.0}"
jar="$sdk/platforms/android-36/android.jar"
mkdir -p .build/media
d="$(mktemp -d .build/media/build.XXXXXX)"
cp Fixture/MediaManifest.xml "$d/AndroidManifest.xml"
mkdir -p "$d/res/values" "$d/res/raw"
cp Fixture/PN-Test.mp4 "$d/res/raw/pntest.mp4"
"$bt/aapt2" compile --dir "$d/res" -o "$d/compiled.zip"
"$bt/aapt2" link -I "$jar" --manifest "$d/AndroidManifest.xml" "$d/compiled.zip" -o "$d/probe.zip"
javac -source 8 -target 8 -classpath "$jar" -d "$d" Fixture/MediaProbe.java
"$bt/d8" --min-api 26 --lib "$jar" --output "$d" "$d"/dev/pn/mediaprobe/*.class
(cd "$d"; zip -q probe.zip classes.dex)
test -f .build/media/probe.p12 || keytool -genkeypair -noprompt -keystore .build/media/probe.p12 -storepass testonly -alias pn -keyalg RSA -dname CN=PNProbe -validity 365
"$bt/zipalign" -f 4 "$d/probe.zip" "$d/aligned.apk"
"$bt/apksigner" sign --ks .build/media/probe.p12 --ks-pass pass:testonly --out .build/media/MediaProbe.apk "$d/aligned.apk"
