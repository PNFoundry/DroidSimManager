#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:/usr/bin:/bin"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
bt="$sdk/build-tools/${BUILD_TOOLS:-36.1.0}"
jar="$sdk/platforms/android-36/android.jar"
mkdir -p .build/host
d="$(mktemp -d .build/host/build.XXXXXX)"
cp Fixture/HostManifest.xml "$d/AndroidManifest.xml"
mkdir -p "$d/res/values" "$d/res/raw" "$d/res/mipmap-anydpi-v26" "$d/res/drawable"
cp Fixture/ProbeIcon.xml "$d/res/mipmap-anydpi-v26/pn.xml"
cp Fixture/ProbeMark.xml "$d/res/drawable/mark.xml"
echo '<resources><string name="hello">Hello PN</string><color name="base">#1644BF</color></resources>' > "$d/res/values/strings.xml"
echo 'Hello PN' > "$d/res/raw/demo.txt"
"$bt/aapt2" compile --dir "$d/res" -o "$d/compiled.zip"
"$bt/aapt2" link -I "$jar" --manifest "$d/AndroidManifest.xml" "$d/compiled.zip" -o "$d/probe.zip"
javac -source 8 -target 8 -classpath "$jar" -d "$d" Fixture/HostProbe.java
"$bt/d8" --min-api 26 --lib "$jar" --output "$d" "$d"/dev/pn/hostprobe/*.class
(cd "$d"; zip -q probe.zip classes.dex)
test -f .build/host/probe.p12 || keytool -genkeypair -noprompt -keystore .build/host/probe.p12 -storepass testonly -alias pn -keyalg RSA -dname CN=PNProbe -validity 365
"$bt/zipalign" -f 4 "$d/probe.zip" "$d/aligned.apk"
"$bt/apksigner" sign --ks .build/host/probe.p12 --ks-pass pass:testonly --out .build/host/HostProbe.apk "$d/aligned.apk"
