#!/usr/bin/env bash
set -euo pipefail
PLIST="$HOME/Library/LaunchAgents/com.busted.app.plist"
launchctl unload "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
rm -rf "$HOME/Applications/Busted.app"
echo "Busted removed. To delete the evidence folder:"
echo "  rm -rf \"$HOME/Library/Application Support/Busted\""
