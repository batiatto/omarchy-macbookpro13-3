#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Keep the MacBook's NVMe SSD out of D3cold, so it wakes up after suspend.
#
# Omarchy ships the same fix (omarchy-nvme-suspend-fix.service), but it writes
# to PCI address 0000:01:00.0, which is the SSD on 13-inch MacBooks. On the
# 15-inch MacBookPro13,3 that address is the AMD GPU, and the SSD (0000:02:00.0)
# is left unprotected. This finds every NVMe controller by its driver instead.
#
# It also detaches the T1 (Touch Bar, webcam; USB 05ac:8600) from USB before
# suspend and attaches it again after resume: with the T1 attached the Mac
# hangs going to sleep and never wakes. After resume the SPI trackpad driver
# (applespi) is reloaded, because it can come back reading garbage, and the
# Touch Bar service (tb) is started again if it was running.
#
#   sudo macbook-suspend-fix.sh install   apply now and at every boot
#   sudo macbook-suspend-fix.sh remove
#   macbook-suspend-fix.sh status
set -euo pipefail
SELF=/usr/local/sbin/macbook-suspend-fix
UNIT=/etc/systemd/system/macbook-nvme-d3cold.service
SLEEP_UNIT=/etc/systemd/system/macbook-sleep.service
STATE=/run/macbook-sleep

t1_device() {
  for d in /sys/bus/usb/devices/*; do
    [ "$(cat "$d/idVendor" 2>/dev/null)" = 05ac ] && [ "$(cat "$d/idProduct" 2>/dev/null)" = 8600 ] \
      && { basename "$d"; return 0; }
  done
  return 0
}

nvme_devices() {
  for d in /sys/bus/pci/drivers/nvme/0000:*; do
    [ -e "$d/d3cold_allowed" ] && echo "$d"
  done
  return 0
}

status() {
  for d in $(nvme_devices); do
    echo "$(basename "$d") nvme d3cold_allowed=$(cat "$d/d3cold_allowed")"
  done
}

case "${1:-status}" in
  apply)
    for d in $(nvme_devices); do echo 0 > "$d/d3cold_allowed"; done
    status
    ;;
  pre)   # before suspend
    mkdir -p "$STATE"
    for s in tb t1-touchbar; do
      if systemctl is-active -q "$s.service"; then echo "$s" >> "$STATE/services"; systemctl stop "$s.service"; fi
    done
    t1=$(t1_device)
    if [ -n "$t1" ]; then echo "$t1" > "$STATE/t1"; echo "$t1" > /sys/bus/usb/drivers/usb/unbind; echo "T1 $t1 detached"; fi
    ;;
  post)  # after resume
    if [ -f "$STATE/t1" ]; then
      # The T1 comes back from sleep unable to take a configuration (error -71):
      # power-cycle its root-hub port so it enumerates from scratch. "1-3" is
      # bus 1, port 3 -> /sys/bus/usb/devices/1-0:1.0/usb1-port3.
      t1=$(cat "$STATE/t1"); bus=${t1%%-*}; port=${t1#*-}
      ctl=/sys/bus/usb/devices/$bus-0:1.0/usb$bus-port$port/disable
      if [ -w "$ctl" ]; then
        echo 1 > "$ctl"; sleep 1; echo 0 > "$ctl"; echo "T1 $t1 port power-cycled"
      else
        echo "$t1" > /sys/bus/usb/drivers/usb/bind || true; echo "T1 $t1 attached"
      fi
      sleep 3
    fi
    modprobe -r applespi && modprobe applespi || modprobe applespi || true
    sleep 2
    if [ -f "$STATE/services" ]; then
      while read -r s; do systemctl start --no-block "$s.service"; done < "$STATE/services"
    fi
    rm -rf "$STATE"
    ;;
  install)
    [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
    install -m 0755 "$(readlink -f "$0")" "$SELF"
    printf '%s\n' '[Unit]' 'Description=MacBook: keep the NVMe SSD out of D3cold (suspend/resume)' \
      'After=sysinit.target' '' '[Service]' 'Type=oneshot' "ExecStart=$SELF apply" \
      '' '[Install]' 'WantedBy=multi-user.target' | install -m 0644 /dev/stdin "$UNIT"
    printf '%s\n' '[Unit]' 'Description=MacBook: detach the T1 around suspend, reset the trackpad after resume' \
      'Before=sleep.target' 'StopWhenUnneeded=yes' '' '[Service]' 'Type=oneshot' 'RemainAfterExit=yes' \
      "ExecStart=$SELF pre" "ExecStop=$SELF post" '' '[Install]' 'WantedBy=sleep.target' \
      | install -m 0644 /dev/stdin "$SLEEP_UNIT"
    systemctl daemon-reload
    systemctl enable --now macbook-nvme-d3cold.service
    systemctl enable macbook-sleep.service
    status
    ;;
  remove)
    [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
    systemctl disable --now macbook-nvme-d3cold.service 2>/dev/null || true
    systemctl disable macbook-sleep.service 2>/dev/null || true
    rm -f "$UNIT" "$SLEEP_UNIT" "$SELF"
    systemctl daemon-reload
    ;;
  status)
    status
    echo "T1: $(t1_device || true)  sleep hook: $(systemctl is-enabled macbook-sleep.service 2>/dev/null || true)"
    ;;
  *) sed -n "2,/^set -euo/{/^set -euo/!p}" "$0"; exit 1 ;;
esac
