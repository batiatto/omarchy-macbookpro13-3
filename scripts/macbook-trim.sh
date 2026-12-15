#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Enable TRIM on an Omarchy install encrypted with LUKS2.
#
# By default dm-crypt drops discard requests, so the SSD never learns which blocks are
# free and fstrim cannot run. This sets the persistent "allow-discards" flag in the LUKS2
# header (applies now and at every boot, no kernel command-line change) and enables the
# weekly fstrim.timer.
#
# Trade-off (cryptsetup FAQ 5.19): with discards, someone holding the disk can see which
# blocks are unused (filesystem type and roughly how full it is). Data stays encrypted.
#
#   sudo macbook-trim.sh install
#   sudo macbook-trim.sh remove
#   macbook-trim.sh status
set -euo pipefail

# The LUKS mapping that holds /, e.g. "root".
mapping() {
  local src; src=$(findmnt -no SOURCE / | sed 's/\[.*//')
  case "$src" in /dev/mapper/*) basename "$src" ;; *) echo "" ;; esac
}

status() {
  local m; m=$(mapping)
  echo "/ on: $(findmnt -no SOURCE,FSTYPE /)"
  [ -n "$m" ] && echo "discards through LUKS ($m): $(lsblk -dno DISC-MAX "/dev/mapper/$m" | tr -d ' ' | sed 's/^0B$/no (0B)/')"
  echo "fstrim.timer: $(systemctl is-enabled fstrim.timer 2>/dev/null || true), next: $(systemctl show fstrim.timer -p NextElapseUSecRealtime --value 2>/dev/null)"
}

need_root() { [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }; }

case "${1:-status}" in
  install)
    need_root
    m=$(mapping); [ -n "$m" ] || { echo "/ is not on a dm-crypt mapping; nothing to do for LUKS" >&2; }
    if [ -n "$m" ]; then
      dev=$(cryptsetup status "$m" | awk '/device:/ {print $2}')
      ver=$(cryptsetup luksDump "$dev" | awk '/^Version:/ {print $2}')
      [ "$ver" = 2 ] || { echo "$dev is LUKS$ver: persistent flags need LUKS2 (add :allow-discards to cryptdevice= instead)" >&2; exit 1; }
      cryptsetup refresh --allow-discards --persistent "$m"
      cryptsetup luksDump "$dev" | grep -i '^Flags'
    fi
    systemctl enable --now fstrim.timer
    echo "first trim (may take a minute):"
    fstrim -av
    status
    ;;
  remove)
    need_root
    systemctl disable --now fstrim.timer || true
    m=$(mapping)
    [ -n "$m" ] && cryptsetup refresh --persistent "$m"   # without --allow-discards: clears the flag
    status
    ;;
  status) status ;;
  *) sed -n "2,/^set -euo/{/^set -euo/!p}" "$0"; exit 1 ;;
esac
