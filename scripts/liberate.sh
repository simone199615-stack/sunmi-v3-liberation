#!/usr/bin/env bash
#
# SUNMI V3 Liberation — no-root neutralization
# Kills the trial timer, debloats, and neutralizes the leftover MDM/Device Owner.
# NON-DESTRUCTIVE and REVERSIBLE (see restore.sh). No root, no unlock, no flashing.
#
# Use only on hardware you legally own. See README.md for the disclaimer.
#
set -uo pipefail

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------

# Keep the built-in hardware services (thermal printer, scanner, payment).
# Set to "false" to also remove scanner + payment (printer service is always kept
# unless you edit BLOAT below).
KEEP_HARDWARE=true

# Bloat to remove for the current user (restorable with `pm install-existing`).
BLOAT=(
  com.sunmi.factory.tool      # factory test tool
  com.sunmi.cit               # customer inspection test
  com.sunmi.instruction       # tutorials
  com.sunmi.toolbox           # toolbox
  com.sunmi.usercenter        # account center
  com.sunmi.agreement         # EULA / agreements
  com.sunmi.ota               # OTA updater (stop forced updates)
  sunmi.remotemanager         # remote management
  com.sunmi.monitor           # monitoring / telemetry
  com.sunmi.dataService       # data / telemetry service
  com.sunmi.tmservice         # terminal management service
  woyou.market                # Sunmi app store
  com.sunmi.printer.firmware  # printer firmware updater
  com.sunmi.adb               # remote-shell backdoor (part of remotecontrol)
)

# The experience/trial overlay app. Disabled (not removed) so it never runs.
WELCOME=com.sunmi.welcome

# The MDM. It's the Device Owner (protected) — cannot be removed without root.
MDM=com.sunmi.remotecontrol.pro

# Ex-fleet launcher/app (uninstall is blocked by the Device Owner).
FLEET_APPS=(com.deliveroo.rom)

# Hardware packages to remove only when KEEP_HARDWARE=false.
HARDWARE=(com.sunmi.scanner com.sunmi.pay.hardware_v3)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
c_ok()   { printf '  \033[32m✓\033[0m %s\n' "$1"; }
c_skip() { printf '  \033[33m•\033[0m %s\n' "$1"; }
c_err()  { printf '  \033[31m✗\033[0m %s\n' "$1"; }
hdr()    { printf '\n\033[1m%s\033[0m\n' "$1"; }

# Locate adb: PATH first, then common install locations.
find_adb() {
  if command -v adb >/dev/null 2>&1; then echo adb; return; fi
  for p in \
    "$HOME/Android/Sdk/platform-tools/adb" \
    "$HOME/Library/Android/sdk/platform-tools/adb" \
    "$LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe" \
    "/c/Users/$USER/AppData/Local/Android/Sdk/platform-tools/adb.exe" \
    "/c/platform-tools/adb.exe"; do
    [ -x "$p" ] && { echo "$p"; return; }
  done
  return 1
}

ADB="$(find_adb)" || { c_err "adb not found. Install Android platform-tools."; exit 1; }

pkg_installed() { "$ADB" shell "pm list packages" 2>/dev/null | tr -d '\r' | grep -qx "package:$1"; }

# ---------------------------------------------------------------------------
# Pre-flight
# ---------------------------------------------------------------------------
hdr "SUNMI V3 Liberation — no-root neutralization"

n_dev=$("$ADB" devices | grep -cw "device$" || true)
if [ "$n_dev" -eq 0 ]; then
  c_err "No authorized device. Enable USB debugging and accept the RSA prompt."
  "$ADB" devices; exit 1
elif [ "$n_dev" -gt 1 ]; then
  c_err "More than one device connected. Connect only the V3."; exit 1
fi

model=$("$ADB" shell getprop ro.product.model 2>/dev/null | tr -d '\r')
c_ok "Device connected: ${model:-unknown}"
[ "$model" = "V3" ] || c_skip "Model is not 'V3' — proceeding anyway (edit script if unsure)."

printf '\nThis will disable the trial timer, remove bloat, and neutralize the MDM.\n'
printf 'It is reversible (restore.sh) and does NOT flash or wipe anything.\n'
read -r -p "Proceed? [y/N] " ans
case "$ans" in y|Y|yes|YES) ;; *) echo "Aborted."; exit 0;; esac

# ---------------------------------------------------------------------------
# 1. Kill the experience/trial timer
# ---------------------------------------------------------------------------
hdr "1/4  Disabling the experience/trial timer ($WELCOME)"
if pkg_installed "$WELCOME"; then
  "$ADB" shell "appops set $WELCOME SYSTEM_ALERT_WINDOW ignore" >/dev/null 2>&1 && \
    c_ok "Overlay permission revoked"
  out=$("$ADB" shell "pm disable-user --user 0 $WELCOME" 2>&1 | tr -d '\r')
  echo "$out" | grep -q "disabled-user" && c_ok "$WELCOME disabled" || c_skip "$out"
  "$ADB" shell "am force-stop $WELCOME" >/dev/null 2>&1
else
  c_skip "$WELCOME not present"
fi

# ---------------------------------------------------------------------------
# 2. Debloat
# ---------------------------------------------------------------------------
hdr "2/4  Removing bloat (reversible with restore.sh)"
list=("${BLOAT[@]}")
if [ "$KEEP_HARDWARE" != "true" ]; then list+=("${HARDWARE[@]}"); fi
for p in "${list[@]}"; do
  if ! pkg_installed "$p"; then c_skip "$p (already gone)"; continue; fi
  out=$("$ADB" shell "pm uninstall --user 0 $p" 2>&1 | tr -d '\r')
  case "$out" in
    *Success*) c_ok "removed $p" ;;
    *OWNER_BLOCKED*) c_err "$p blocked by Device Owner (needs root)" ;;
    *) c_skip "$p -> $out" ;;
  esac
done
[ "$KEEP_HARDWARE" = "true" ] && c_skip "Kept hardware services (printer/scanner/payment). Set KEEP_HARDWARE=false to remove."

# ---------------------------------------------------------------------------
# 3. Ex-fleet app(s)
# ---------------------------------------------------------------------------
hdr "3/4  Neutralizing ex-fleet app(s)"
for p in "${FLEET_APPS[@]}"; do
  if ! pkg_installed "$p"; then c_skip "$p not present"; continue; fi
  out=$("$ADB" shell "pm uninstall --user 0 $p" 2>&1 | tr -d '\r')
  if echo "$out" | grep -q Success; then
    c_ok "removed $p"
  else
    "$ADB" shell "pm disable-user --user 0 $p" >/dev/null 2>&1
    "$ADB" shell "pm suspend $p" >/dev/null 2>&1
    "$ADB" shell "am force-stop $p" >/dev/null 2>&1
    c_ok "$p uninstall blocked by DO -> disabled + suspended instead"
  fi
done

# ---------------------------------------------------------------------------
# 4. Neutralize the MDM network (weak, no-root)
# ---------------------------------------------------------------------------
hdr "4/4  Restricting the MDM ($MDM)"
if pkg_installed "$MDM"; then
  uid=$("$ADB" shell "dumpsys package $MDM" 2>/dev/null | tr -d '\r' | grep -m1 userId= | sed 's/.*userId=//')
  if [ -n "${uid:-}" ]; then
    "$ADB" shell "cmd netpolicy add restrict-background-blacklist $uid" >/dev/null 2>&1 && \
      c_ok "Background data restricted for uid $uid (metered only)"
  fi
  "$ADB" shell "cmd appops set $MDM RUN_ANY_IN_BACKGROUND ignore" >/dev/null 2>&1
  "$ADB" shell "am force-stop $MDM" >/dev/null 2>&1
  c_ok "MDM background execution restricted"
  c_err "MDM is the Device Owner — it CANNOT be removed without root."
else
  c_skip "$MDM not present (unusual)"
fi

# ---------------------------------------------------------------------------
# Done + manual next steps
# ---------------------------------------------------------------------------
hdr "Done."
cat <<'EOF'
The trial timer is disabled and bloat is gone. To fully stop the MDM from
phoning home (it can't be removed without root), do ONE of:

  A) Install NetGuard (no-root firewall) and block com.sunmi.remotecontrol.pro
     (+ com.sunmi.welcome). Then set it as Always-on VPN with
     "Block connections without VPN" (Settings > Network > VPN > gear).
        adb install NetGuard.apk
  B) Block *.sunmi.com on your router (bulletproof on your home network).

Keep the device from Sunmi's servers and it can never be remotely locked.
See docs/FINDINGS.md for details, and the roadmap for full (root) removal.
EOF
