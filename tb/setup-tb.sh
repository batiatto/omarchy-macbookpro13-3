#!/bin/bash
# Install tb as the always-on Touch Bar (replaces Apple's strip, also after reboot).
#  - copies tb + assets to /usr/local/lib/tb, /usr/local/bin/tb -> there
#  - HID rebind udev rule only acts on the T1 in USB config 1 (Apple strip mode);
#    in config 2 the touch panel must stay on hid-generic so tb can read touches
#  - tb.service (systemd) replaces t1-touchbar.service
# Undo: systemctl disable --now tb; systemctl enable t1-touchbar; tb restore
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
IDLE="${IDLE:-20}"

R=/etc/udev/rules.d/99-ibridge-hid-rebind.rules
if ! grep -q 'ATTRS{idProduct}=="8600", ATTRS{bConfigurationValue}' "$R"; then
  cp "$R" "$R.bak.$(date +%s)"
  sed -i 's/ ATTRS{bConfigurationValue}=="1",//' "$R"
  sed -i 's/DRIVER=="hid-generic", \\/DRIVER=="hid-generic", ATTRS{idProduct}=="8600", ATTRS{bConfigurationValue}=="1", \\/; s/DRIVER=="hid-sensor-hub", \\/DRIVER=="hid-sensor-hub", ATTRS{idProduct}=="8600", ATTRS{bConfigurationValue}=="1", \\/' "$R"
  udevadm control --reload
fi

pkill -f '/usr/local/bin/tb (carousel|play|image|text|test)' 2>/dev/null || true
install -d /usr/local/lib/tb/assets
install -m 0755 "$HERE/tb" /usr/local/lib/tb/tb
cp "$HERE"/assets/*.png /usr/local/lib/tb/assets/
ln -sfn /usr/local/lib/tb/tb /usr/local/bin/tb

cat > /etc/systemd/system/tb.service <<UNIT
[Unit]
Description=T1 Touch Bar (tb): media keys, Fn -> F1-F12, carousel when idle
After=systemd-udev-trigger.service systemd-udevd.service
Conflicts=t1-touchbar.service

[Service]
ExecStart=/usr/local/lib/tb/tb daemon --idle $IDLE
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl disable t1-touchbar.service 2>/dev/null || true
systemctl enable --now tb.service
sleep 6
systemctl --no-pager -n 8 status tb.service | sed -n '1,4p;/tb:/p'
