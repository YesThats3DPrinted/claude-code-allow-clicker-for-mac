#!/usr/bin/env bash
# Rebuilds ClaudeAllowClicker.app from clicker-app.applescript.
# NOTE: rebuilding changes the app's code signature, which RESETS its
# Accessibility grant. After running this you must re-grant the app
# (the script resets the stale TCC record for you to make that clean).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

APP="ClaudeAllowClicker.app"
BUNDLE_ID="com.yesthats3dprinted.claudeallowclicker"

# Stop any running instance.
pkill -f "ClaudeAllowClicker.app/Contents/MacOS/applet" 2>/dev/null || true

rm -rf "$APP"
osacompile -o "$APP" clicker-app.applescript

PLIST="$PWD/$APP/Contents/Info.plist"
defaults write "$PLIST" CFBundleIdentifier -string "$BUNDLE_ID"
defaults write "$PLIST" CFBundleName -string "ClaudeAllowClicker"
defaults write "$PLIST" LSUIElement -bool true
defaults write "$PLIST" LSMinimumSystemVersion -string "10.13"
plutil -convert xml1 "$PLIST"
codesign --force --deep -s - "$PWD/$APP" >/dev/null 2>&1

# Clear any stale Accessibility record so the re-grant matches this fresh build.
tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true

echo "Built $APP (id $BUNDLE_ID)."
echo "Accessibility record was reset — you must re-enable the app in"
echo "System Settings > Privacy & Security > Accessibility before it can click."
