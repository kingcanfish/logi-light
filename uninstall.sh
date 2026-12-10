#!/bin/bash
# Stop the LaunchAgent, restore the mouse lighting, and remove LogiLight.app.
LABEL=local.logi-light
APP="$HOME/Applications/LogiLight.app"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
"$APP/Contents/MacOS/logi-light" on 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$APP"
echo "Uninstalled."
