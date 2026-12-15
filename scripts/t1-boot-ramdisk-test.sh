#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Test: boot the T1 into Apple's restore ramdisk (RAM only) and stop.
# Flashes nothing. Writes only T1 RAM plus the auto-boot=false NVRAM variable
# (which the real procedure sets anyway). To get the T1 back to plain recovery
# afterwards, reboot the Mac.
set -uo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
W="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)/work"
PRIV=/var/lib/t1-touchbar/private
FW="$W/firmware/usr/standalone/firmware/iBridge1_1Customer.bundle/Contents/Resources"
LIBS="$W/prefix/lib"
install -d -o root -g root -m 700 /var/lib/t1-touchbar "$PRIV" "$PRIV/cache"
LOG="$PRIV/ramdisk-test.private.log"
MUXLOG="$PRIV/usbmuxd.private.log"
install -m 600 /dev/null "$LOG"
install -m 600 /dev/null "$MUXLOG"

# Private patched usbmuxd (no system usbmuxd is installed on this machine).
systemctl stop t1-usbmuxd.service 2>/dev/null
systemd-run --quiet --collect --unit=t1-usbmuxd --property=Type=simple \
  --property=StandardOutput=null --property=StandardError=null \
  env LD_LIBRARY_PATH="$LIBS" "$W/usbmuxd/src/usbmuxd" -f -v -U root -l "$MUXLOG"
sleep 2
systemctl is-active --quiet t1-usbmuxd.service && echo "private usbmuxd: running" || { echo "private usbmuxd failed to start"; exit 1; }

echo "Booting T1 restore ramdisk (takes up to a few minutes)..."
env LD_LIBRARY_PATH="$LIBS" \
  IDEVICERESTORE_RESTORE_BOOT_ARGS='rd=md0 -restore IOUSBDeviceController-configuration=standardMuxOnly' \
  "$W/idevicerestore/src/idevicerestore" -y -z --variant 'Customer Boot' \
  -C "$PRIV/cache" "$FW" >"$LOG" 2>&1
rc=$?

systemctl stop t1-usbmuxd.service 2>/dev/null
echo "exit code: $rc"
echo "--- USB state now:"
for d in /sys/bus/usb/devices/*/; do
  [ "$(cat "$d/idVendor" 2>/dev/null)" = 05ac ] || continue
  echo "  05ac:$(cat "$d/idProduct") $(cat "$d/product" 2>/dev/null)"
done
echo "--- tool output (filtered):"
grep -E 'Found device|Identified|Variant|boot-args|Sending|sending|iBEC|Ramdisk|DeviceTree|RestoreSEP|KernelCache|Waiting|restore mode|reconnect|disconnect|personaliz|ERROR|Unable|Failed|failed|DONE|Exiting' "$LOG" \
  | grep -viE 'ECID|nonce|serial|[0-9a-f]{16,}' | head -60
