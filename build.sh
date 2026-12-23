#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${1:-$PWD/buds6pro for mac.app}"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
mkdir -p "$app/Contents/"{MacOS,Resources} "$temp/buds6pro for mac.iconset"
cp Info.plist "$app/Contents/"
cp Buds.png "$app/Contents/Resources/"
swift Icon.swift "$temp/large.png"
for n in 16 32 128 256 512; do
 sips -z "$n" "$n" "$temp/large.png" --out "$temp/buds6pro for mac.iconset/icon_${n}x${n}.png" >/dev/null
 sips -z "$((2*n))" "$((2*n))" "$temp/large.png" --out "$temp/buds6pro for mac.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$temp/buds6pro for mac.iconset" -o "$app/Contents/Resources/buds6pro for mac.icns"
mkdir -p "$app/Contents/Helpers"
ditto YouTube "$app/Contents/Resources/YouTube"
swiftc -O -module-name BudsYouTube Bridge.swift -o "$app/Contents/Helpers/BudsYouTube"
codesign --force --sign - "$app/Contents/Helpers/BudsYouTube"
swiftc -O -module-name Buds6ProForMac -target "$(uname -m)-apple-macosx15.0" Model.swift Media.swift Playback.swift Wire.swift Buds.swift Volume.swift Panel.swift Buds6ProForMac.swift -o "$app/Contents/MacOS/buds6pro for mac"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
