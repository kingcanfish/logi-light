#!/bin/bash
# Build LogiLight.app and install it as a login LaunchAgent.
set -euo pipefail
cd "$(dirname "$0")"

LABEL=local.logi-light
APP="$HOME/Applications/LogiLight.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/logi-light.log"

mkdir -p build
clang -c -O2 usb/usb_control.c -o build/usb_control.o
swiftc -O -import-objc-header usb/usb_control.h HIDPP.swift app/main.swift build/usb_control.o -o build/logi-light

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true

mkdir -p "$APP/Contents/MacOS"
cp build/logi-light "$APP/Contents/MacOS/logi-light"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>LogiLight</string>
  <key>CFBundleExecutable</key><string>logi-light</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign --force --sign - --identifier "$LABEL" "$APP"
# The ad-hoc signature changes on every build, which silently invalidates the old Input Monitoring grant.
# Reset it so macOS prompts again instead of showing a toggle that is on but no longer works.
tccutil reset ListenEvent "$LABEL" >/dev/null 2>&1 || true

mkdir -p "$(dirname "$PLIST")"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array>
    <string>$APP/Contents/MacOS/logi-light</string><string>daemon</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
EOF

launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Installed. Log: $LOG"
