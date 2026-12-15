#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# EXPERIMENT: switch the T1 to USB configuration 2 (display mode) and let the
# kernel's appletbdrm (T2 Touch Bar display driver) try to drive it.
#   sudo tb-display-experiment.sh try      do the experiment, report
#   sudo tb-display-experiment.sh revert   back to the normal Touch Bar (config 1)
# Worst case: the Touch Bar goes blank until 'revert' or a reboot.
set -u
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
LOG=/var/lib/t1-touchbar/display-experiment.log

dev() {
  for d in /sys/bus/usb/devices/*/; do
    [ "$(cat "$d/idVendor" 2>/dev/null)" = 05ac ] && [ "$(cat "$d/idProduct" 2>/dev/null)" = 8600 ] && { echo "${d%/}"; return; }
  done
}
D=$(dev)
[ -n "$D" ] || { echo "T1 (05ac:8600) not found"; exit 1; }

report() {
  echo "--- config: $(cat "$D/bConfigurationValue")"
  for i in "$D":*; do
    [ -e "$i/bInterfaceClass" ] || continue
    printf '   %s class=%s driver=%s\n' "$(basename "$i")" "$(cat "$i/bInterfaceClass")" \
      "$(basename "$(readlink -f "$i/driver")" 2>/dev/null || echo none)"
  done
  echo "--- DRM / framebuffer:"
  for c in /sys/class/drm/card*; do
    [ -e "$c/device/driver" ] && echo "   $(basename "$c") -> $(basename "$(readlink -f "$c/device/driver")")"
  done
  for f in /sys/class/graphics/fb*; do
    [ -e "$f/name" ] && echo "   $(basename "$f"): $(cat "$f/name") $(cat "$f/virtual_size" 2>/dev/null)"
  done
  echo "--- input devices from the T1:"
  grep -B1 -A4 'Vendor=05ac Product=8600' /proc/bus/input/devices | grep -E '^N:|^H:' | sed 's/^/   /'
  echo "--- kernel messages:"
  dmesg | grep -iE 'appletbdrm|apple-ibridge|apple-touchbar|8600|\[drm\].*(apple|touch)' | tail -15 | sed 's/^/   /'
}

case "${1:-}" in
  try)
    {
    echo "=== before"; report
    echo "=== unloading the normal Touch Bar driver"
    modprobe -r apple_touchbar 2>&1; modprobe -r apple_ibridge 2>&1
    echo "=== switching T1 to configuration 2"
    echo 2 > "$D/bConfigurationValue" && sleep 3
    echo "=== appletbdrm with the T1 id"
    modprobe appletbdrm
    echo "05ac 8600 10" > /sys/bus/usb/drivers/appletbdrm/new_id 2>&1
    sleep 4
    echo "=== after"; report
    } 2>&1 | tee "$LOG"
    ;;
  revert)
    echo "05ac 8600 10" > /sys/bus/usb/drivers/appletbdrm/remove_id 2>/dev/null
    modprobe -r appletbdrm 2>/dev/null
    echo 1 > "$D/bConfigurationValue"; sleep 3
    /usr/local/sbin/t1-touchbar-enable
    report
    ;;
  *) sed -n 2,6p "$0" ;;
esac
