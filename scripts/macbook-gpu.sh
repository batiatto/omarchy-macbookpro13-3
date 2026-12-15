#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Choose which GPU drives the internal display of a MacBookPro13,3 (Intel HD 530
# or AMD Radeon Pro 450/455/460), through the Mac firmware's gpu-power-prefs
# NVRAM variable (format from 0xbb/gpu-switch, MIT: Bierbaumer, Heider, Bargholz).
#
#   sudo macbook-gpu.sh status
#   sudo macbook-gpu.sh try-intel   Intel for the NEXT boot only (auto-reverts after it)
#   sudo macbook-gpu.sh confirm     keep Intel permanently (run while booted on Intel)
#   sudo macbook-gpu.sh amd         back to AMD (the default) from the next boot
#
# Trial mode: try-intel arms a flag; early in the next boot a service sets the
# variable back to AMD (that boot still runs on Intel). If the screen stays black,
# just power-cycle: you are back on AMD. Last resort: NVRAM reset at power-on
# (Option+Command+P+R), which also clears this variable.
set -euo pipefail
VAR=/sys/firmware/efi/efivars/gpu-power-prefs-fa4ce28d-b62f-4c99-9cc3-6815686e30f9
STATE=/var/lib/macbook-gpu
SELF=/usr/local/sbin/macbook-gpu

need_root() { [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }; }

pref() { # current preference: intel | amd | unset
  [ -e "$VAR" ] || { echo unset; return; }
  case "$(od -An -tx1 -j4 -N1 "$VAR" | tr -d ' ')" in 01) echo intel;; *) echo amd;; esac
}

set_pref() { # 1 = Intel, 0 = AMD
  [ -d /sys/firmware/efi/efivars ] || { echo "not booted in EFI mode"; exit 1; }
  chattr -i "$VAR" 2>/dev/null || true
  printf "\x07\x00\x00\x00\x0$1\x00\x00\x00" > "$VAR"
  chattr +i "$VAR" 2>/dev/null || true
}

panel_gpu() { # which driver owns the connected internal panel
  for c in /sys/class/drm/card*-eDP-*; do
    [ "$(cat "$c/status" 2>/dev/null)" = connected ] || continue
    basename "$(readlink -f "$c/../device/driver")"
    return
  done
  echo none
}

install_self() {
  install -m 0755 "$(readlink -f "$0")" "$SELF"
  cat > /etc/systemd/system/macbook-gpu-trial.service <<'EOF'
[Unit]
Description=MacBook GPU trial: revert gpu-power-prefs to AMD after one Intel boot
DefaultDependencies=no
After=local-fs.target sys-firmware-efi-efivars.mount
Before=sysinit.target
ConditionPathExists=/var/lib/macbook-gpu/trial

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/macbook-gpu boot

[Install]
WantedBy=sysinit.target
EOF
  systemctl daemon-reload
  systemctl enable macbook-gpu-trial.service >/dev/null 2>&1
}

case "${1:-status}" in
  status)
    echo "firmware preference : $(pref)"
    echo "internal panel on   : $(panel_gpu)"
    for d in /sys/bus/pci/devices/0000:01:00.0; do
      [ -e "$d" ] && echo "AMD dGPU power      : $(cat "$d/power_state" 2>/dev/null) (runtime $(cat "$d/power/runtime_status"))"
    done
    if [ -e "$STATE/trial" ]; then echo "trial               : armed (next boot on Intel, then back to AMD)"; fi
    if [ -e "$STATE/trial-booted" ]; then echo "trial               : this/last boot was the Intel trial; 'confirm' to keep it"; fi
    ;;
  try-intel)
    need_root
    install_self
    install -d "$STATE"
    rm -f "$STATE/trial-booted"
    touch "$STATE/trial"
    set_pref 1
    echo "firmware preference: $(pref). Trial armed: reboot now."
    echo "If the screen stays black: hold the power button, boot again -> back on AMD."
    ;;
  boot)        # run by macbook-gpu-trial.service early in the trial boot
    set_pref 0
    rm -f "$STATE/trial"
    date -Is > "$STATE/trial-booted"
    ;;
  confirm)
    need_root
    [ "$(panel_gpu)" = i915 ] || { echo "the panel is not on Intel right now; refusing to confirm"; exit 1; }
    set_pref 1
    rm -f "$STATE/trial" "$STATE/trial-booted"
    echo "Intel kept permanently (firmware preference: $(pref))"
    ;;
  amd)
    need_root
    set_pref 0
    rm -f "$STATE/trial" "$STATE/trial-booted"
    echo "AMD from the next boot (firmware preference: $(pref))"
    ;;
  *) sed -n 2,17p "$0"; exit 1 ;;
esac
