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
#   sudo macbook-gpu.sh dgpu-off    power the AMD down now (only if nothing uses it)
#   sudo macbook-gpu.sh dgpu-on     power it back up
#
# confirm also makes Hyprland use only the Intel GPU (/dev/dri/igpu, via
# ~/.config/uwsm/env.d/30-macbook-igpu, active only while the panel is on Intel)
# and enables macbook-dgpu-off.service, which powers the AMD down at every boot
# once the boot splash and the greeter have let go of it (a udev rule keeps
# desktop apps from opening it meanwhile; dgpu-on lets them use it again).
# Escape hatches: add macbook.dgpu=on to the kernel command line (Limine: press
# e) to skip it for one boot; if a power-off attempt ever hangs the machine, the
# next boot notices and disables the service.
# vga_switcheroo's OFF does not check for users, so dgpu-off refuses while any
# process has the AMD's DRM nodes open.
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
    [ -n "$(head -1 "$c/modes" 2>/dev/null)" ] || continue   # gmux fakes "connected" on the other GPU
    basename "$(readlink -f "$c/../device/driver")"
    return
  done
  echo none
}

amd_pci() {
  for c in /sys/class/drm/card*; do
    [ "$(basename "$(readlink -f "$c/device/driver")" 2>/dev/null)" = amdgpu ] && { readlink -f "$c/device"; return; }
  done
  return 0
}

amd_users() { # processes holding the AMD's card/render nodes
  local dev n args=()
  dev=$(amd_pci); [ -n "$dev" ] || return 0
  for n in "$dev"/drm/*; do
    [ ${#args[@]} -gt 0 ] && args+=(-o)
    args+=(-lname "/dev/dri/$(basename "$n")")
  done
  find /proc/[0-9]*/fd -maxdepth 1 \( "${args[@]}" \) 2>/dev/null \
    | cut -d/ -f3 | sort -un | while read -r pid; do echo "$pid $(cat "/proc/$pid/comm" 2>/dev/null)"; done
}

stamp() { echo "[$(cut -d' ' -f1 /proc/uptime)s] $*"; }

switcheroo() {
  mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug
  echo "$1" > /sys/kernel/debug/vgaswitcheroo/switch
}

dgpu_off() { # $1 = seconds to wait for users to go away
  local t=0 users
  [ "$(panel_gpu)" = i915 ] || { echo "panel is not on Intel; leaving the AMD on"; return 1; }
  stamp "checking for AMD users"
  local last=""
  while users=$(amd_users); [ -n "$users" ]; do
    [ "$users" = "$last" ] || stamp "AMD in use by: $(echo $users); waiting"
    last=$users
    if [ "$t" -ge "${1:-0}" ]; then
      echo "AMD still in use, not powering it off:"; echo "$users" | sed 's/^/  /'; return 1
    fi
    sleep 2; t=$((t + 2))
  done
  stamp "vga_switcheroo OFF"
  switcheroo OFF
  stamp "done"
  sed 's/^/  /' /sys/kernel/debug/vgaswitcheroo/switch
}

write_file() { # write_file PATH MODE  (content on stdin)
  install -m "$2" /dev/stdin "$1"
}

install_igpu_only() {
  printf '%s\n' '# /dev/dri/igpu -> the Intel GPU (a path without ":" for AQ_DRM_DEVICES)' \
    'SUBSYSTEM=="drm", KERNEL=="card[0-9]*", DRIVERS=="i915", SYMLINK+="dri/igpu"' \
    '# Intel mode: the AMD nodes are root-only, so desktop apps (browsers, Mesa) skip the' \
    '# (72-: after 70-uaccess, before 73-seat-late applies the seat ACL)' \
    '# AMD and it can be powered off. macbook-gpu.sh dgpu-on opens the render node again.' \
    'SUBSYSTEM=="drm", KERNEL=="card[0-9]*|renderD*", DRIVERS=="amdgpu", MODE="0600", GROUP="root", TAG-="uaccess"' \
    | write_file /etc/udev/rules.d/72-macbook-igpu.rules 0644
  rm -f /etc/udev/rules.d/61-macbook-igpu.rules   # older name: ran before 70-uaccess re-added the ACL
  udevadm control --reload
  udevadm trigger --subsystem-match=drm --action=add
  local user="${SUDO_USER:-}" home
  if [ -n "$user" ]; then
    home=$(getent passwd "$user" | cut -d: -f6)
    install -d -o "$user" -g "$(id -gn "$user")" "$home/.config/uwsm" "$home/.config/uwsm/env.d"
    printf '%s\n' \
      '# MacBookPro13,3: draw only on the Intel GPU while it drives the internal panel,' \
      '# so the AMD can be powered off (scripts/macbook-gpu.sh). Move this file out of' \
      '# env.d to undo.' \
      'if [ -e /dev/dri/igpu ] && [ -n "$(cat /sys/class/drm/$(basename "$(readlink -f /dev/dri/igpu)")-eDP-*/modes 2>/dev/null)" ]; then' \
      '  export AQ_DRM_DEVICES=/dev/dri/igpu' \
      'fi' | write_file "$home/.config/uwsm/env.d/30-macbook-igpu" 0644
    chown "$user:" "$home/.config/uwsm/env.d/30-macbook-igpu"
  fi
  printf '%s\n' '[Unit]' \
    'Description=MacBook: power off the AMD dGPU while the Intel GPU drives the panel' \
    'After=systemd-udev-settle.service' \
    'ConditionKernelCommandLine=!macbook.dgpu=on' '' '[Service]' 'Type=simple' \
    'ExecStart=/usr/local/sbin/macbook-gpu dgpu-auto' '' '[Install]' 'WantedBy=graphical.target' \
    | write_file /etc/systemd/system/macbook-dgpu-off.service 0644
  systemctl daemon-reload
  systemctl enable macbook-dgpu-off.service >/dev/null 2>&1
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
    install_self
    set_pref 1
    rm -f "$STATE/trial" "$STATE/trial-booted"
    install_igpu_only
    echo "Intel kept permanently (firmware preference: $(pref))"
    echo "Hyprland will use only the Intel GPU from the next login, and the AMD is"
    echo "powered off at every boot. Reboot, then: sudo macbook-gpu.sh status"
    ;;
  dgpu-off)
    need_root
    for n in "$(amd_pci)"/drm/renderD*; do chmod 0600 "/dev/dri/$(basename "$n")"; done
    dgpu_off 0
    ;;
  dgpu-auto)   # macbook-dgpu-off.service, in the background at every boot
    if [ -e "$STATE/dgpu-off-attempt" ]; then   # last attempt never finished (freeze?)
      echo "previous power-off attempt did not finish: disabling macbook-dgpu-off.service"
      rm -f "$STATE/dgpu-off-attempt"
      systemctl disable macbook-dgpu-off.service
      exit 0
    fi
    stamp "waiting for amdgpu"
    for _ in $(seq 30); do [ -n "$(amd_pci)" ] && break; sleep 1; done   # amdgpu loaded?
    # the boot splash hold (~20 s) and the greeter (until login) lend the AMD out:
    # dgpu_off waits for them. Desktop apps cannot open it (udev rule), so once
    # they let go it stays free.
    install -d "$STATE"; touch "$STATE/dgpu-off-attempt"; sync
    dgpu_off 3600 || true
    rm -f "$STATE/dgpu-off-attempt"; sync
    ;;
  dgpu-on)
    need_root
    switcheroo ON
    sleep 1
    for n in "$(amd_pci)"/drm/renderD*; do chmod 0666 "/dev/dri/$(basename "$n")"; done
    echo "AMD dGPU powered on; apps can use it, e.g. DRI_PRIME=1 <program>"
    echo "(sudo macbook-gpu.sh dgpu-off when done, after closing them)"
    ;;
  amd)
    need_root
    set_pref 0
    rm -f "$STATE/trial" "$STATE/trial-booted"
    systemctl disable macbook-dgpu-off.service >/dev/null 2>&1 || true
    rm -f /etc/udev/rules.d/72-macbook-igpu.rules /etc/udev/rules.d/61-macbook-igpu.rules
    udevadm control --reload
    echo "AMD from the next boot (firmware preference: $(pref))"
    ;;
  *) sed -n "2,/^set -euo/{/^set -euo/!p}" "$0"; exit 1 ;;
esac
