#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# T1 (MacBookPro13,3 / x619ap) EmbeddedOS activation, one stage at a time.
#   sudo t1-activate.sh frst      reset only the T1 back to recovery (05ac:1281)
#   sudo t1-activate.sh pass-a    restore T1 firmware and create its FDRData
#   sudo t1-activate.sh pass-b    restore again replaying FDRData; save image+ticket pair
#   sudo t1-activate.sh phase14   boot the saved image -> should give 05ac:8600 for good
#   sudo t1-activate.sh status    show T1 USB state and saved files (sizes only)
# Private files live in /var/lib/t1-touchbar/private (root only).
# Never calls SOCW. Never writes to the EFI partition (that is a separate step).
set -uo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }

W="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)/work"
PRIV=/var/lib/t1-touchbar/private
FW="$W/firmware/usr/standalone/firmware/iBridge1_1Customer.bundle/Contents/Resources"
LIBS="$W/prefix/lib"
BIN="$W/idevicerestore/src/idevicerestore"
MUX="$W/usbmuxd/src/usbmuxd"
RESTORE_ARGS='rd=md0 -restore IOUSBDeviceController-configuration=standardMuxOnly'
install -d -o root -g root -m 700 /var/lib/t1-touchbar "$PRIV" "$PRIV/cache"

t1_pid() {
  for d in /sys/bus/usb/devices/*/; do
    [ "$(cat "$d/idVendor" 2>/dev/null)" = 05ac ] || continue
    case "$(cat "$d/idProduct")" in 1281|8600) cat "$d/idProduct"; return;; esac
  done
  echo none
}

wait_for() { # wait_for PID SECONDS
  local i
  for i in $(seq 1 $(( $2 * 4 ))); do
    [ "$(t1_pid)" = "$1" ] && return 0
    sleep 0.25
  done
  return 1
}

frst() {
  modprobe acpi_call || { echo "acpi_call not available"; return 1; }
  printf '%s' '\_SB.PCI0.XHC1.RHUB.ASOC.FRST' > /proc/acpi/call
  echo "FRST result: $(tr -cd '[:print:]' </proc/acpi/call)"
  if wait_for 1281 20; then echo "T1 is in recovery (05ac:1281)"; else echo "T1 did not reach recovery; state: $(t1_pid)"; return 1; fi
}

mux_start() {
  systemctl stop t1-usbmuxd.service 2>/dev/null
  install -m 600 /dev/null "$PRIV/usbmuxd.private.log"
  systemd-run --quiet --collect --unit=t1-usbmuxd --property=Type=simple \
    --property=StandardOutput=null --property=StandardError=null \
    env LD_LIBRARY_PATH="$LIBS" "$MUX" -f -v -U root -l "$PRIV/usbmuxd.private.log"
  sleep 2
  systemctl is-active --quiet t1-usbmuxd.service || { echo "private usbmuxd failed to start"; return 1; }
}
mux_stop() { systemctl stop t1-usbmuxd.service 2>/dev/null; }

show_log() { # whitelisted, non-identifying lines only
  grep -E 'Found device|Identified|boot-args|Sending (iBEC|Restore)|restore mode|T1 |Status:|status|DataRequest|data request|Unknown|About to send|Done sending|Restore Finished|DONE|RESTORE FAILED|ERROR|Unable|Failed|failed|Checkpoint' "$1" \
    | grep -viE 'ECID|nonce|serial|[0-9a-f]{16,}' | tail -n 80
}

require_recovery() {
  local st; st=$(t1_pid)
  [ "$st" = 1281 ] && return 0
  echo "T1 is not in recovery (state: $st); resetting it with FRST first"
  sleep 3
  [ "$(t1_pid)" = 1281 ] && return 0
  frst || { echo "could not bring the T1 to recovery"; exit 1; }
}

run_restore() { # run_restore NAME [extra env...]
  local name=$1; shift
  local log="$PRIV/$name.private.log"
  install -m 600 /dev/null "$log"
  mux_start || exit 1
  echo "Running $name (several minutes; it talks to Apple's servers)..."
  env LD_LIBRARY_PATH="$LIBS" IDEVICERESTORE_T1_EMBEDDEDOS=1 \
    IDEVICERESTORE_RESTORE_BOOT_ARGS="$RESTORE_ARGS" "$@" \
    "$BIN" -y --variant 'Customer Boot' -C "$PRIV/cache" --logfile="$PRIV/$name.tool.private.log" "$FW" >"$log" 2>&1
  local rc=$?
  echo "exit code: $rc"
  show_log "$log"
  if [ $rc -eq 0 ] && grep -q 'DONE' "$log"; then
    echo "--- finished; waiting 10 s, then resetting the T1"
    sleep 10
    mux_stop
    frst
  else
    mux_stop
    echo "--- $name did NOT finish. Nothing was written to EFI. Tell Claude."
    exit 1
  fi
}

case "${1:-}" in
  status)
    echo "T1 USB: $(t1_pid)"
    ls -la "$PRIV" 2>/dev/null | awk '{print $1, $5, $9}' | grep -vE 'log$' ;;
  frst)
    frst ;;
  pass-a)
    require_recovery
    if [ -s "$PRIV/FDRData" ]; then echo "FDRData already exists; skip to pass-b (or move it away to redo)"; exit 1; fi
    run_restore pass-a IDEVICERESTORE_T1_FDR_OUTPUT="$PRIV/FDRData"
    if [ -s "$PRIV/FDRData" ] && env LD_LIBRARY_PATH="$LIBS" "$W/prefix/bin/plistutil" -i "$PRIV/FDRData" -o /dev/null; then
      echo "FDRData: $(stat -c %s "$PRIV/FDRData") bytes, valid plist. Next: sudo $0 pass-b"
    else
      echo "FDRData missing or invalid"; exit 1
    fi ;;
  pass-b)
    require_recovery
    [ -s "$PRIV/FDRData" ] || { echo "no FDRData; run pass-a first"; exit 1; }
    rm -f "$PRIV/combined.preflight.memboot" "$PRIV/preflight.apticket" "$PRIV/FDRData.replayed"
    run_restore pass-b \
      IDEVICERESTORE_T1_FDR_INPUT="$PRIV/FDRData" \
      IDEVICERESTORE_T1_FDR_OUTPUT="$PRIV/FDRData.replayed" \
      IDEVICERESTORE_T1_PREFLIGHT_MEMBOOT_SAVE="$PRIV/combined.preflight.memboot" \
      IDEVICERESTORE_T1_PREFLIGHT_TICKET_SAVE="$PRIV/preflight.apticket"
    stat -c '%n %s bytes' "$PRIV/combined.preflight.memboot" "$PRIV/preflight.apticket" 2>&1 | sed "s#$PRIV/##"
    if [ -s "$PRIV/FDRData.replayed" ]; then
      cmp -s "$PRIV/FDRData" "$PRIV/FDRData.replayed" && echo "FDR replay matches" || echo "FDR replay DIFFERS (tell Claude)"
    fi
    echo "Next: sudo $0 phase14" ;;
  phase14)
    require_recovery
    for f in combined.preflight.memboot preflight.apticket; do [ -s "$PRIV/$f" ] || { echo "missing $f; run pass-b"; exit 1; }; done
    mux_stop
    log="$PRIV/phase14.private.log"; install -m 600 /dev/null "$log"
    env LD_LIBRARY_PATH="$LIBS" IDEVICERESTORE_T1_PHASE14=1 \
      IDEVICERESTORE_MEMBOOT_FILE="$PRIV/combined.preflight.memboot" \
      IDEVICERESTORE_T1_APTICKET_FILE="$PRIV/preflight.apticket" \
      IDEVICERESTORE_RESTORE_BOOT_ARGS='rd=md0' \
      "$BIN" -y --variant 'Customer Boot' "$FW" >"$log" 2>&1
    echo "phase-14 dispatch exit: $?"
    show_log "$log"
    echo "Watching USB for 30 s..."
    a=0; r=0; n=0
    for s in $(seq 1 120); do
      case "$(t1_pid)" in 8600) a=$((a+1));; 1281) r=$((r+1));; *) n=$((n+1));; esac
      sleep 0.25
    done
    echo "samples: iBridge(8600)=$a recovery(1281)=$r absent=$n"
    [ $r -eq 0 ] && [ $a -ge 60 ] && echo "SUCCESS: T1 is running EmbeddedOS" || echo "T1 did not stay up (do NOT write anything to EFI). Tell Claude." ;;
  *)
    sed -n 2,9p "$0" ;;
esac
