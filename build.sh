#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="Build/Xing Xing.app"
res="$app/Contents/Resources"
mkdir -p "$res" "$app/Contents/MacOS" Build/XingXing.iconset
cp Info.plist "$app/Contents/"
bash Source/Voice/build.sh "$app"
cp assets/*.mesh Source/Pet.metal "$res/"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -O -whole-module-optimization Source/*.swift -o "$app/Contents/MacOS/XingXing"
"$app/Contents/MacOS/XingXing" --check "$res" Build
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" Build/icon.png --out "Build/XingXing.iconset/icon_${n}x${n}.png" >/dev/null
  sips -z "$((n*2))" "$((n*2))" Build/icon.png --out "Build/XingXing.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns Build/XingXing.iconset -o "$res/XingXing.icns"
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" Build/Xing-Xing-Mac.zip
