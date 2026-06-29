#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

DEST="$HOME/Applications/Busted.app"
PLIST="$HOME/Library/LaunchAgents/com.busted.app.plist"

[ -d "build/Busted.app" ] || { echo "Run scripts/bundle-app.sh first"; exit 1; }
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "build/Busted.app" "$DEST"

cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.busted.app</string>
  <key>ProgramArguments</key>
  <array><string>$DEST/Contents/MacOS/BustedApp</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
PLIST

launchctl unload "$PLIST" 2>/dev/null || true
launchctl load "$PLIST"
echo "Busted LaunchAgent installed."
