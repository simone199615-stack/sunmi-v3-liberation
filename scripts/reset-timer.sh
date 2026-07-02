#!/usr/bin/env bash
#
# SUNMI V3 — reset the "Experiencing – N days left" trial timer to 14 days.
#
# The countdown is stored in com.sunmi.welcome's MMKV data. Clearing the app data
# wipes the anchor. Only useful if you keep com.sunmi.welcome ENABLED; if you ran
# liberate.sh (which disables it), the timer never runs and you don't need this.
#
# Note: after a clear, the app re-seeds the 14-day value only when it can reach
# api.sunmi.com. If Sunmi is blocked/offline, no countdown runs at all.
#
set -uo pipefail
WELCOME=com.sunmi.welcome
find_adb(){ command -v adb >/dev/null 2>&1 && { echo adb; return; }
  for p in "$HOME/Android/Sdk/platform-tools/adb" "$HOME/Library/Android/sdk/platform-tools/adb" \
           "$LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe" \
           "/c/Users/$USER/AppData/Local/Android/Sdk/platform-tools/adb.exe"; do
    [ -x "$p" ] && { echo "$p"; return; }; done; return 1; }
ADB="$(find_adb)" || { echo "adb not found"; exit 1; }

"$ADB" shell "pm enable $WELCOME" >/dev/null 2>&1
out=$("$ADB" shell "pm clear $WELCOME" 2>&1 | tr -d '\r')
echo "$out" | grep -q Success && echo "✓ Trial timer data cleared (resets to 14 days on next server-reachable init)." || echo "✗ $out"
