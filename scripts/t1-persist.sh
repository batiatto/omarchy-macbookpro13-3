#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Make the T1 Touch Bar persistent:
#  1. install the live-proven T1 files on the EFI partition (EFI/APPLE/EMBEDDEDOS),
#     where the Mac firmware loads them at power-on
#  2. load the Touch Bar driver late in boot with a systemd service
# Only adds files; touches nothing of Limine or Linux on the EFI partition.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
W="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)/work"
PRIV=/var/lib/t1-touchbar/private
BUNDLE="$W/firmware/usr/standalone/firmware/iBridge1_1Customer.bundle"
ESP=$(for m in /boot/efi /efi /boot; do [ "$(findmnt -no FSTYPE "$m" 2>/dev/null)" = vfat ] && { echo "$m"; break; }; done)
[ -n "$ESP" ] || { echo "EFI partition not found (looked at /boot/efi, /efi, /boot)"; exit 1; }
DEST="$ESP/EFI/APPLE/EMBEDDEDOS"

[ "$(findmnt -no FSTYPE "$ESP")" = vfat ] || { echo "$ESP is not the EFI partition"; exit 1; }
for f in "$PRIV/combined.preflight.memboot" "$PRIV/FDRData" "$BUNDLE/Contents/version.plist"; do
  [ -s "$f" ] || { echo "missing $f"; exit 1; }
done
df -h "$ESP" | tail -1 | awk '{print "EFI free space:", $4}'

echo "==> 1. backup of the current EFI file list and any existing T1 files"
install -d -m 700 /var/lib/t1-touchbar/efi-backup
find "$ESP" -type f -printf '%P %s\n' > /var/lib/t1-touchbar/efi-backup/esp-file-list.before.txt
if [ -d "$DEST" ]; then cp -a "$DEST/." /var/lib/t1-touchbar/efi-backup/; fi

echo "==> 2. installing T1 files (atomic rename)"
install -d "$DEST"
put() { # put SRC NAME
  install -m 644 "$1" "$DEST/.$2.new"
  sync -f "$DEST/.$2.new"
  mv -f "$DEST/.$2.new" "$DEST/$2"
}
put "$PRIV/combined.preflight.memboot" combined.memboot
put "$PRIV/FDRData" FDRData
put "$BUNDLE/Contents/version.plist" version.plist
sync -f "$DEST/combined.memboot"
cmp -s "$PRIV/combined.preflight.memboot" "$DEST/combined.memboot" && echo "   combined.memboot verified"
cmp -s "$PRIV/FDRData" "$DEST/FDRData" && echo "   FDRData verified"
cmp -s "$BUNDLE/Contents/version.plist" "$DEST/version.plist" && echo "   version.plist verified"
ls -la "$DEST" | awk 'NR>1 {print "  ", $5, $9}'

echo "==> 3. Touch Bar driver at boot (late, safe)"
install -m 755 /dev/stdin /usr/local/sbin/t1-touchbar-enable <<'EOF'
#!/bin/sh
# Load the T1 Touch Bar driver and make sure both iBridge HID interfaces use it.
modprobe apple_ibridge skip_acpi_power=1 || exit 1
modprobe apple_touchbar
sleep 1
for h in /sys/bus/hid/devices/0003:05AC:8600.*; do
  [ -e "$h" ] || continue
  id=$(basename "$h")
  cur=$(basename "$(readlink -f "$h/driver")" 2>/dev/null)
  [ "$cur" = apple-ibridge-hid ] && continue
  [ -n "$cur" ] && echo "$id" > "/sys/bus/hid/drivers/$cur/unbind"
  echo "$id" > /sys/bus/hid/drivers/apple-ibridge-hid/bind
done
exit 0
EOF
cat > /etc/systemd/system/t1-touchbar.service <<'EOF'
[Unit]
Description=Apple T1 Touch Bar driver
# Late on purpose: if anything goes wrong it cannot block boot.
After=multi-user.target
ConditionPathExistsGlob=/sys/bus/hid/devices/0003:05AC:8600.*

[Service]
Type=oneshot
RemainAfterExit=yes
TimeoutStartSec=60
ExecStart=/usr/local/sbin/t1-touchbar-enable

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
if systemctl is-enabled --quiet tb.service 2>/dev/null; then
  echo "   tb.service is enabled: leaving Apple's strip service disabled"
else
  systemctl enable t1-touchbar.service 2>&1 | tail -1
fi
echo "==> done. Driver rebuilds automatically on kernel updates (DKMS):"
dkms status apple-ib-drv
