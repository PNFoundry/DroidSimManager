#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --arch arm64 --product Manager
swift build -c release --arch arm64 --product DroidSimMCP
bin="$(swift build -c release --arch arm64 --show-bin-path)"
app="dist/PN DroidSim Manager 0.5.13.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
mkdir -p "$app/Contents/Helpers"
cp "$bin/DroidSimMCP" "$app/Contents/Helpers/"
codesign --force --sign - "$app/Contents/Helpers/DroidSimMCP"
cp "$bin/Manager" "$app/Contents/MacOS/Manager"
swift scripts/icon.swift
iconutil -c icns .build/PN.iconset -o "$app/Contents/Resources/PN.icns"
cp Fixture/PN-Test.mp4 LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Manager</string>
<key>CFBundleIdentifier</key><string>dev.pn.droidsim.manager</string>
<key>CFBundleName</key><string>PN DroidSim Manager</string>
<key>CFBundleDisplayName</key><string>PN DroidSim Manager</string>
<key>CFBundleShortVersionString</key><string>0.5.13</string>
<key>CFBundleVersion</key><string>26</string>
<key>PNReleaseChannel</key><string>beta</string>
<key>CFBundleIconFile</key><string>PN</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>ru</string></array>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Android Package</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>com.android.package-archive</string></array>
</dict></array>
<key>UTImportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>com.android.package-archive</string>
<key>UTTypeConformsTo</key><array><string>public.zip-archive</string><string>public.data</string></array>
<key>UTTypeTagSpecification</key><dict>
<key>public.filename-extension</key><array><string>apk</string></array>
<key>public.mime-type</key><string>application/vnd.android.package-archive</string>
</dict></dict></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
file "$app/Contents/MacOS/Manager"
if [[ "${1:-}" == "--dmg" ]]; then
  # Check the mounted payload too. Hybrid HFS images can add Finder metadata.
  stage="$(mktemp -d .build/dmg.XXXXXX)"
  mkdir "$stage/root"
  swift scripts/dmg-background.swift "$stage"
  version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
  swift scripts/guide.swift "$version" "$stage/root/README.pdf"
  cp "$stage/root/README.pdf" "dist/README-$version.pdf"
  installed="PN DroidSim Manager.app"
  volume="PN DroidSim Manager $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist") Beta"
  if [[ -e "/Volumes/$volume" ]]; then
    volume="$volume ($(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist"))"
  fi
  if [[ -e "/Volumes/$volume" ]]; then
    echo "Eject /Volumes/$volume before packaging to avoid a numbered background path." >&2
    exit 1
  fi
  ditto "$app" "$stage/root/$installed"
  codesign --verify --strict "$stage/root/$installed"
  PYTHONPATH="$PWD/.build/dmgtools" python3 -m dmgbuild -s scripts/dmg-settings.py \
    -D "stage=$PWD/$stage" -D "app=$installed" "$volume" "$stage/verified.dmg"
  hdiutil verify "$stage/verified.dmg"
  point="$PWD/$stage/mount"
  mkdir "$point"
  hdiutil attach -nobrowse -readonly -mountpoint "$point" "$stage/verified.dmg"
  trap 'hdiutil detach "$point"' EXIT
  test "$(readlink "$point/Applications")" = /Applications
  cmp "$stage/root/README.pdf" "$point/README.pdf"
  test -s "$point/.DS_Store"
  test -s "$point/.background.tiff"
  codesign --verify --deep --strict "$point/$installed"
  PYTHONPATH="$PWD/.build/dmgtools" python3 - "$point" "$installed" "$volume" <<'PYTHON'
import sys
from ds_store import DSStore
from mac_alias import Alias
from mac_alias.bookmark import kBookmarkPath, kBookmarkVolumePath
with DSStore.open(sys.argv[1]+"/.DS_Store","r") as layout:
    mount="/Volumes/"+sys.argv[3]
    bookmark=layout["."]["pBBk"]
    alias=Alias.from_bytes(layout["."]["icvp"]["backgroundImageAlias"])
    assert bookmark[kBookmarkVolumePath]==mount and bookmark[kBookmarkPath]==[".background.tiff"]
    assert alias.volume.posix_path==mount and alias.target.posix_path.lstrip("/")==".background.tiff"
    print("PASS background bookmark and alias",mount)
    for item,expected in [(sys.argv[2],(196,135)),("Applications",(624,135)),("README.pdf",(196,383))]:
        position=layout[item]["Iloc"]
        assert position==expected, (item,position)
    assert layout["."]["icvp"]["backgroundType"]==2
    assert layout["."]["bwsp"]["WindowBounds"] == "{{120, 120}, {820, 636}}"
    assert layout["README.pdf"]["Iloc"][1]+112//2+40 <= 636-68-58, "README label clipped by Finder bars"
    print("PASS Finder frame, layout and custom background")
PYTHON
  hdiutil detach "$point"
  trap - EXIT
  mv -f "$stage/verified.dmg" "dist/PN-DroidSim-0.5.13-arm64.dmg"
  (cd dist; shasum -a 256 PN-DroidSim-0.5.13-arm64.dmg > PN-DroidSim-0.5.13-arm64.dmg.sha256)
fi
