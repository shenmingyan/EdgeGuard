#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/.build"
APP="$ROOT/dist/EdgeGuard.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$BUILD" "$APP"
mkdir -p "$BUILD" "$MACOS" "$RESOURCES"

xcrun swiftc "$ROOT/Sources/EdgeGuard/main.swift" \
  -o "$BUILD/EdgeGuard" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework ServiceManagement

cp "$BUILD/EdgeGuard" "$MACOS/EdgeGuard"
cp "$ROOT/Assets/EdgeGuard.icns" "$RESOURCES/EdgeGuard.icns"
chmod 755 "$MACOS/EdgeGuard"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleDisplayName</key><string>EdgeGuard</string>
  <key>CFBundleExecutable</key><string>EdgeGuard</string>
  <key>CFBundleIconFile</key><string>EdgeGuard</string>
  <key>CFBundleIdentifier</key><string>com.shenmingyan.edgeguard</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>EdgeGuard</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Built: $APP"
