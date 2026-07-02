# SUNMI V3 — Technical findings

Reverse-engineering notes on the lock/management stack of a second-hand SUNMI V3
(ex-Deliveroo fleet unit), and how each layer was identified. All done over `adb`
with **no root**.

## Device

| Property | Value |
|---|---|
| Model | SUNMI V3 (`ro.product.model=V3`, device code `T5F1A`) |
| SoC | Qualcomm **QCM4325** (platform `bengal`), arm64-v8a |
| Android | 13 (SDK 33) |
| Build | `SUNMI/V3/V3:13/TKQ1.230110.001/4.5.5_757:user/release-keys` |
| Partitions | A/B, with dedicated `init_boot` (GKI) |
| Bootloader | **locked** (`ro.boot.flash.locked=1`), but OEM unlock **allowed** (`sys.oem_unlock_allowed=1`) |
| ADB shell | uid 2000, SELinux **enforcing**, no `su`, no root |

## The three layers of lock

### 1. Experience / trial timer

- Shown as a floating overlay badge **"Experiencing — N days left"** drawn by
  `com.sunmi.welcome` (permission `SYSTEM_ALERT_WINDOW`).
- Activity: `com.sunmi.welcome/.ui.activity.SunmiActivateActivity`.
- Countdown logged as `experienceCountdown: 剩余倒计时：<seconds>` — ~14 days in
  **seconds**.
- **It is NOT wall-clock based:** jumping the system clock forward 16 days did **not**
  reduce the countdown (it kept decrementing 1/sec of real elapsed time). Clock
  tricks (forward or back) do nothing.
- **Storage:** the anchor lives in the app's **MMKV** store
  (`/data/user/0/com.sunmi.welcome/files/mmkv/mmkv.default`).
- **The initial value is seeded from the server** on first init. After
  `pm clear com.sunmi.welcome`, if the app **can't reach `api.sunmi.com`**, the
  countdown does **not** start at all (it fails with `V3ConfigErrorException:
  network not connected` / `http config empty` and no `experienceCountdown` runs).
- **Neutralization (no root):** `pm disable-user --user 0 com.sunmi.welcome` — the
  app can't run, so the timer never runs, regardless of network. `pm clear` resets
  it if you prefer to keep it enabled.

### 2. MDM Device Owner

- `dumpsys device_policy` shows an **active Device Owner**:
  `com.sunmi.remotecontrol.pro/.receiver.MyAdminReceiver`,
  `isOrganizationOwnedDevice=true`.
- Declared policies include `wipe-data` and `force-lock`.
- This is why `pm uninstall` of the MDM **and** of the ex-fleet app returns
  `DELETE_FAILED_OWNER_BLOCKED`, and `pm disable-user` returns *"Cannot disable a
  protected package"*.
- `cmd device_policy remove-active-admin` only works for `testOnly` admins → **cannot
  remove without root**. There is no `clear-device-owner` shell command.
- The MDM checks in with `https://api.sunmi.com/` (alarm
  `com.sunmi.remotecontrol.action.UPLOAD_BASE_INFO`).
- **Neutralization (no root):** you cannot remove it, but you can cut its network:
  `cmd netpolicy add restrict-background-blacklist <uid>` (metered only — weak) plus
  a proper **per-app firewall (NetGuard, no-root VPN)** blocking
  `com.sunmi.remotecontrol.pro`, and/or a **router block of `*.sunmi.com`**. With
  NetGuard set as **Always-on VPN + "Block connections without VPN"**, it survives
  reboot and closes the boot window.

### 3. `dev_lock` (lease lock)

- System prop `ro.sunmi.dev_lock_on=true` (read-only, in the system partition →
  survives factory reset) plus settings `sunmi_wait_unlock_app` /
  `sunmi_noneed_unlock_app` and gateway `httpGateWay=https://api.sunmi.com/`.
- This is the fleet/lease lock framework. Removing/flipping it needs **root**
  (`resetprop` via Magisk).

## Why re-activation fails (`10112038`)

Connecting to the internet and letting the device try to activate ends in:

```
V3InitWrapper: wait init source timeout
com.sunmilib.exception.V3ConfigErrorException
ActivateViewModel: ServerException[code:-101 msg:(10112038)]
activateBtnState: status: -2
```

Verified **server-side rejection**, not a local problem: restoring every removed
Sunmi package changed nothing, the device reaches `api.sunmi.com` fine (ping OK), and
the clock is correct. The unit activated once (under the fleet account), and after a
factory reset the Sunmi backend no longer permits self-activation of an ex-fleet
device — only the original owner can release it server-side.

**Consequence:** you can't make it "yours" via activation, but you also can't be
re-enrolled under someone else's MDM by accident. The no-root neutralization is the
practical fix; root is the permanent one.

## Factory reset does NOT help

Empirically: activate → factory reset → device asks to re-activate again. The Device
Owner re-provisions and `ro.sunmi.dev_lock_on` is in the read-only system image, so a
reset only wipes your data (and this tool's changes) — it does not free the device.

## What survives / what's safe

- **Safe & reversible (no root):** disabling/uninstalling-for-user apps, revoking
  appops, `pm clear`, netpolicy, NetGuard, router blocks. None of this can brick the
  device.
- **Root path (QCM4325):** EDL/QFIL **read** is non-destructive; the only real risk is
  in the later **write** (unlock + flash patched `init_boot`), which is mitigated by
  taking a full EDL backup first (it doubles as the recovery image).

## Package map

**Removed** (`pm uninstall --user 0`, restorable): `com.sunmi.factory.tool`,
`com.sunmi.cit`, `com.sunmi.instruction`, `com.sunmi.toolbox`, `com.sunmi.usercenter`,
`com.sunmi.agreement`, `com.sunmi.ota`, `sunmi.remotemanager`, `com.sunmi.monitor`,
`com.sunmi.dataService`, `com.sunmi.tmservice`, `woyou.market`,
`com.sunmi.printer.firmware`, `com.sunmi.adb`.

**Disabled** (experience/timer): `com.sunmi.welcome`.

**Kept** (core / hardware — do not remove): `com.sunmi`, `com.sunmi.baseservice`,
`com.sunmi.osmanager` (all share the system UID / are core), `woyou.aidlservice.jiuiv5`
(built-in thermal printer + cash drawer), `com.sunmi.scanner`,
`com.sunmi.pay.hardware_v3` (optional hardware — remove if unused).

**Cannot remove without root** (Device Owner, protected): `com.sunmi.remotecontrol.pro`.

**Ex-fleet app** (uninstall blocked by DO → disabled + suspended instead):
`com.deliveroo.rom`.
