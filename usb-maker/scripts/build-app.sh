#!/bin/bash
# Builds "BMC+ USB Maker.app" and its DMG. Run on a Mac with Xcode.
#   scripts/build-app.sh [folder holding bmcos-*.img and .json]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
IMAGE_DIR="${1:-}"
OUT=build
APP="$OUT/BMC+ USB Maker.app"
DMG="$OUT/BMC-USB-Maker-$VERSION.dmg"

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$OUT/icon.iconset"

swift build -c release --arch arm64 --arch x86_64 --product BMCUSBMaker
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
cp "$BIN/BMCUSBMaker" "$APP/Contents/MacOS/BMC+ USB Maker"

for size in 16 32 128 256 512; do
  sips -z $size $size Resources/icon-1024.png --out "$OUT/icon.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Resources/icon-1024.png --out "$OUT/icon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$OUT/icon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cp Resources/*.ttf Resources/Geist-LICENSE.txt Resources/logo.png Resources/wall.jpg "$APP/Contents/Resources/"

if [ -n "$IMAGE_DIR" ]; then
  shopt -s nullglob
  manifests=("$IMAGE_DIR"/bmcos-*.json "$IMAGE_DIR"/bmcplus-os-*.json)
  [ "${#manifests[@]}" -eq 1 ] && [ -f "${manifests[0]}" ] || { echo "Need exactly one bmcos-*.json in $IMAGE_DIR"; exit 1; }
  read -r file sha < <(python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); print(m["file"], m["sha256"])' "${manifests[0]}")
  [ "$file" = "$(basename "$file")" ] || { echo "Bad file name in manifest"; exit 1; }
  echo "$sha  $IMAGE_DIR/$file" | shasum -a 256 -c -
  cp "${manifests[0]}" "$IMAGE_DIR/$file" "$APP/Contents/Resources/"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>BMC+ USB Maker</string>
  <key>CFBundleDisplayName</key><string>BMC+ USB Maker</string>
  <key>CFBundleExecutable</key><string>BMC+ USB Maker</string>
  <key>CFBundleIdentifier</key><string>tv.bmcplus.usbmaker</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>${GITHUB_RUN_NUMBER:-1}</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSRemovableVolumesUsageDescription</key><string>BMC+ USB Maker writes BMC+ OS to the USB stick you choose.</string>
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"

# "-" is a local signature. It keeps the app intact but doesn't name a
# developer, so macOS asks before the first open.
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict --verbose=2 "$APP"

dmgbuild -s scripts/dmg-settings.py -D app="$APP" "BMC+ USB Maker" "$DMG"
hdiutil verify "$DMG"
(cd "$OUT" && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
