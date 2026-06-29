#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP="Busted.app"
BIN=".build/release/BustedApp"

swift build -c release

rm -rf "build/$APP"
mkdir -p "build/$APP/Contents/MacOS" "build/$APP/Contents/Resources"
cp "$BIN" "build/$APP/Contents/MacOS/BustedApp"

# Bundle every resource (siren.mp3, optional jumpscare.mp4/png, etc.) if present.
[ -d "Resources" ] && cp -R Resources/. "build/$APP/Contents/Resources/" 2>/dev/null || true

cat > "build/$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Busted</string>
  <key>CFBundleIdentifier</key><string>com.busted.app</string>
  <key>CFBundleExecutable</key><string>BustedApp</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSCameraUsageDescription</key>
  <string>Busted captures a photo of whoever touches your screen while you are away, as evidence.</string>
  <key>NSBluetoothAlwaysUsageDescription</key>
  <string>Busted detects your iPhone proximity to automatically arm and disarm itself.</string>
</dict></plist>
PLIST

# Signing identity. Default is ad-hoc (`-`), which builds and runs locally with
# no Apple account. NOTE: ad-hoc re-signs change the cdhash every build, so macOS
# TCC treats each build as a new program and Input Monitoring / Camera / Bluetooth
# grants break on every rebuild. For a daily-driver install, set a STABLE Apple
# Development identity so those grants persist across rebuilds: put your cert SHA
# in scripts/signing.env (gitignored), e.g.
#   BUSTED_SIGN_IDENTITY=XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX
[ -f "$(dirname "$0")/signing.env" ] && . "$(dirname "$0")/signing.env"
SIGN_IDENTITY="${BUSTED_SIGN_IDENTITY:--}"
codesign --force --deep --sign "$SIGN_IDENTITY" "build/$APP"
echo "Built and signed build/$APP (identity: $SIGN_IDENTITY)"
codesign --verify --verbose "build/$APP" && echo "codesign OK"
