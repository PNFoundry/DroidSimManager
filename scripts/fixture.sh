#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:/usr/bin:/bin"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
bt="$sdk/build-tools/${BUILD_TOOLS:-36.1.0}"
jar="$sdk/platforms/android-36/android.jar"
mkdir -p .build/sample .build/fixture
d="$(mktemp -d .build/fixture/test.XXXXXX)"
javac -source 8 -target 8 -classpath "$jar" -d "$d" Fixture/Counter.java
"$bt/d8" --min-api 26 --lib "$jar" --output "$d" "$d/dev/pn/counter/Counter.class"
test -f .build/fixture/local.p12 || keytool -genkeypair -noprompt -keystore ".build/fixture/local.p12" -storepass testonly -alias pn -keyalg RSA -dname CN=Test -validity 30
modes=(normal noLauncher wrongABI)
if [[ "${PN_COMPARE:-}" == 1 ]]; then modes+=(newer); fi
for mode in "${modes[@]}"; do
  cp Fixture/AndroidManifest.xml "$d/AndroidManifest.xml"
  if [[ "$mode" == newer ]]; then sed -i '' 's/versionCode="1"/versionCode="2"/;s/versionName="1.0"/versionName="2.0"/' "$d/AndroidManifest.xml"; fi
  if [[ "$mode" == noLauncher ]]; then sed -i '' '/<intent-filter>/,/<\/intent-filter>/d' "$d/AndroidManifest.xml"; fi
  "$bt/aapt2" link -I "$jar" --manifest "$d/AndroidManifest.xml" -o "$d/$mode.zip"
  (cd "$d"; zip -q "$mode.zip" classes.dex)
  if [[ "$mode" == wrongABI ]]; then (cd "$d"; mkdir -p lib/x86; echo test > lib/x86/libtest.so; zip -q "$mode.zip" lib/x86/libtest.so); fi
  out="$d/$mode.apk"
  if [[ "$mode" == normal ]]; then out=".build/sample/PN Тест & Demo.apk"; fi
  "$bt/zipalign" -f 4 "$d/$mode.zip" "$d/aligned.zip"
  "$bt/apksigner" sign --ks ".build/fixture/local.p12" --ks-pass pass:testonly --out "$out" "$d/aligned.zip"
done
echo "$d"
