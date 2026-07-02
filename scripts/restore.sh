#!/usr/bin/env bash
#
# SUNMI V3 Liberation — restore / undo
# Re-installs (for the user) and re-enables everything liberate.sh changed.
#
set -uo pipefail

ALL=(
  com.sunmi.factory.tool com.sunmi.cit com.sunmi.instruction com.sunmi.toolbox
  com.sunmi.usercenter com.sunmi.agreement com.sunmi.ota sunmi.remotemanager
  com.sunmi.monitor com.sunmi.dataService com.sunmi.tmservice woyou.market
  com.sunmi.printer.firmware com.sunmi.adb com.sunmi.scanner com.sunmi.pay.hardware_v3
)
WELCOME=com.sunmi.welcome
MDM=com.sunmi.remotecontrol.pro
FLEET_APPS=(com.deliveroo.rom)

c_ok(){ printf '  \033[32m✓\033[0m %s\n' "$1"; }
c_skip(){ printf '  \033[33m•\033[0m %s\n' "$1"; }

find_adb(){ command -v adb >/dev/null 2>&1 && { echo adb; return; }
  for p in "$HOME/Android/Sdk/platform-tools/adb" "$HOME/Library/Android/sdk/platform-tools/adb" \
           "$LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe" \
           "/c/Users/$USER/AppData/Local/Android/Sdk/platform-tools/adb.exe"; do
    [ -x "$p" ] && { echo "$p"; return; }; done; return 1; }
ADB="$(find_adb)" || { echo "adb not found"; exit 1; }

printf '\n\033[1mRestoring SUNMI V3 to pre-liberation state\033[0m\n'

# Re-enable + re-install-for-user everything
for p in "${ALL[@]}" "$WELCOME"; do
  "$ADB" shell "pm install-existing $p" >/dev/null 2>&1
  "$ADB" shell "pm enable $p" >/dev/null 2>&1
  c_ok "restored $p"
done
"$ADB" shell "appops set $WELCOME SYSTEM_ALERT_WINDOW allow" >/dev/null 2>&1 && c_ok "welcome overlay re-allowed"

# Ex-fleet apps
for p in "${FLEET_APPS[@]}"; do
  "$ADB" shell "pm unsuspend $p" >/dev/null 2>&1
  "$ADB" shell "pm enable $p" >/dev/null 2>&1
  "$ADB" shell "pm install-existing $p" >/dev/null 2>&1
  c_ok "restored $p"
done

# MDM network restriction
uid=$("$ADB" shell "dumpsys package $MDM" 2>/dev/null | tr -d '\r' | grep -m1 userId= | sed 's/.*userId=//')
[ -n "${uid:-}" ] && "$ADB" shell "cmd netpolicy remove restrict-background-blacklist $uid" >/dev/null 2>&1 && c_ok "MDM network restriction removed"
"$ADB" shell "cmd appops set $MDM RUN_ANY_IN_BACKGROUND allow" >/dev/null 2>&1

printf '\nDone. A reboot is recommended. (This does not touch NetGuard or router rules.)\n'
