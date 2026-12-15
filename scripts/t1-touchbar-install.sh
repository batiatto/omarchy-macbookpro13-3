#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Install the kernel-7 T1 Touch Bar driver (AJ-dev-i60/t1-touchbar, apple-ib-drv)
# on Arch via DKMS, then load it live and hand both iBridge HID interfaces to it.
# Does NOT enable loading at boot yet (that comes after the live test works).
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
W="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)/work"
REPO="$W/ext/t1-touchbar/apple-ib-drv"
NAME=apple-ib-drv
VER=0.1
SRC=/usr/src/$NAME-$VER

echo "==> DKMS build/install for $(uname -r)"
install -d "$SRC"
cp "$REPO"/{Makefile,apple-ibridge.c,apple-ibridge.h,apple-touchbar.c,hid-ids.h,dkms.conf} "$SRC"/
dkms status -m $NAME -v $VER 2>/dev/null | grep -q . || dkms add -m $NAME -v $VER
dkms build -m $NAME -v $VER -k "$(uname -r)" 2>&1 | tail -2
dkms install -m $NAME -v $VER -k "$(uname -r)" --force 2>&1 | tail -2

echo "==> config: skip the SOCW ACPI call (it freezes T1 Macs)"
install -m644 "$REPO/packaging/apple-touchbar.modprobe.conf" /etc/modprobe.d/apple-touchbar.conf

echo "==> udev: iBridge USB config 1 + no autosuspend; give its HID interfaces to apple-ibridge-hid"
install -m644 "$REPO/packaging/99-ibridge.rules" /etc/udev/rules.d/99-ibridge.rules
cat > /etc/udev/rules.d/99-ibridge-hid-rebind.rules <<'EOF'
# hid-generic / hid-sensor-hub race apple-ibridge-hid for the T1 iBridge (05ac:8600)
# HID interfaces; the Touch Bar needs BOTH on apple-ibridge-hid.
ACTION=="bind", SUBSYSTEM=="hid", ENV{HID_ID}=="0003:000005AC:00008600", DRIVER=="hid-generic", ATTRS{idProduct}=="8600", ATTRS{bConfigurationValue}=="1", \
  RUN+="/bin/sh -c 'echo %k > /sys/bus/hid/drivers/hid-generic/unbind; echo %k > /sys/bus/hid/drivers/apple-ibridge-hid/bind'"
ACTION=="bind", SUBSYSTEM=="hid", ENV{HID_ID}=="0003:000005AC:00008600", DRIVER=="hid-sensor-hub", ATTRS{idProduct}=="8600", ATTRS{bConfigurationValue}=="1", \
  RUN+="/bin/sh -c 'echo %k > /sys/bus/hid/drivers/hid-sensor-hub/unbind; echo %k > /sys/bus/hid/drivers/apple-ibridge-hid/bind'"
EOF
udevadm control --reload

echo "==> loading the driver live"
modprobe apple_ibridge skip_acpi_power=1
modprobe apple_touchbar
sleep 1
for h in /sys/bus/hid/devices/0003:05AC:8600.*; do
  id=$(basename "$h")
  cur=$(basename "$(readlink -f "$h/driver")" 2>/dev/null || echo none)
  if [ "$cur" != apple-ibridge-hid ]; then
    [ "$cur" != none ] && echo "$id" > "/sys/bus/hid/drivers/$cur/unbind"
    echo "$id" > /sys/bus/hid/drivers/apple-ibridge-hid/bind || echo "   bind of $id failed"
  fi
done
sleep 2

echo "==> result"
for h in /sys/bus/hid/devices/*05AC:8600* /sys/bus/hid/devices/*1D6B:030[12]*; do
  [ -e "$h" ] || continue
  echo "   $(basename "$h") -> $(basename "$(readlink -f "$h/driver")" 2>/dev/null || echo unbound)"
done
lsmod | awk '$1 ~ /apple_ibridge|apple_touchbar/ {print "   loaded:", $1}'
dmesg | grep -iE 'skip_acpi_power|apple-ibridge|apple-touchbar|appletb' | tail -8 | sed 's/^/   /'
TB_IDLE=$(find /sys/bus/hid/devices -maxdepth 2 -name idle_timeout -print -quit)
[ -n "$TB_IDLE" ] && echo -1 > "$TB_IDLE" && echo "   idle_timeout set to -1 (bar stays lit while testing)"
