#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Prep: install acpi_call, look (read-only) for the T1 reset method in the
# ACPI tables, and check the EFI partition. Executes no ACPI method.
set -uo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }

echo "=== acpi_call"
if ! pacman -Q acpi_call-dkms >/dev/null 2>&1; then
  pacman -S --needed --noconfirm acpi_call-dkms 2>&1 | tail -3
fi
modprobe acpi_call && echo "acpi_call loaded: $(test -e /proc/acpi/call && echo yes || echo NO)"

echo "=== ACPI tables: T1 (ASOC) methods present?"
for t in /sys/firmware/acpi/tables/DSDT /sys/firmware/acpi/tables/SSDT*; do
  if grep -aq 'ASOC' "$t" 2>/dev/null; then
    m=$(grep -aoE 'FRST|SOCW|SOCR|SPWR' "$t" | sort | uniq -c | tr '\n' ' ')
    echo "  $(basename "$t"): has ASOC; methods: $m"
  fi
done
grep -aoE 'XHC1|XHC_|RHUB' /sys/firmware/acpi/tables/DSDT 2>/dev/null | sort | uniq -c | tr '\n' ' '; echo

echo "=== EFI partition"
findmnt -no TARGET,SOURCE,FSTYPE /boot
ls -la /boot/EFI 2>&1
ls -laR /boot/EFI/APPLE 2>&1 | head -20

echo "=== T1 USB state"
for d in /sys/bus/usb/devices/*/; do
  [ "$(cat "$d/idVendor" 2>/dev/null)" = 05ac ] || continue
  echo "  05ac:$(cat "$d/idProduct") $(cat "$d/product" 2>/dev/null)"
done
