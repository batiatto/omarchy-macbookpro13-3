#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Find out why a MacBook does not wake up from suspend. Save your work first:
# a failed test needs a forced power-off (hold the power button).
#
#   sudo macbook-suspend-test.sh devices   suspend+resume every driver, without really
#                                          sleeping (comes back by itself after ~5 s)
#   sudo macbook-suspend-test.sh platform|processors|core
#                                          same, going one stage deeper each time
#                                          (late/noirq + firmware prep, CPUs off, syscore)
#   sudo macbook-suspend-test.sh debug [stage]
#                                          like platform, but prints every device's
#                                          suspend step on the console: run it from a
#                                          text console (Ctrl+Alt+F3) and photograph
#                                          the last lines if it hangs
#   sudo macbook-suspend-test.sh s2idle    really sleep, in s2idle mode (no firmware S3)
#   sudo macbook-suspend-test.sh deep      really sleep, in deep (S3) mode
#   sudo macbook-suspend-test.sh trace     deep sleep with pm_trace: if it hangs, the
#                                          next boot names the device (RTC clock gets
#                                          scrambled; NTP fixes it)
#   macbook-suspend-test.sh result         after a forced power-off: what pm_trace saw
set -euo pipefail
need_root() { [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }; }

case "${1:-}" in
  devices|platform|processors|core)
    need_root
    echo "${2:-deep}" > /sys/power/mem_sleep
    echo "$1" > /sys/power/pm_test
    echo "pm_test=$1 ($(sed 's/.*\[\(.*\)\].*/\1/' /sys/power/mem_sleep)): ~5 s, then it resumes by itself..."
    echo mem > /sys/power/state || true
    echo none > /sys/power/pm_test
    echo "back: the $1 stage works."
    journalctl -k -b --no-pager -o short-monotonic | grep -E 'gmux|PM: suspend (entry|exit)|pm_test' | tail -6
    ;;
  debug)
    need_root
    case "$(tty)" in /dev/tty[0-9]*) ;; *) echo "run this from a text console (Ctrl+Alt+F3), not a terminal window"; exit 1;; esac
    setfont -d 2>/dev/null || true                        # bigger console font for the photo
    echo 1 > /sys/power/pm_print_times                    # "calling <device>" / "returned" per step
    echo N > /sys/module/printk/parameters/console_suspend # keep printing while suspending
    dmesg -n 8                                            # everything to the console
    echo deep > /sys/power/mem_sleep
    echo "${2:-platform}" > /sys/power/pm_test
    echo "pm_test=${2:-platform} with per-device logging. If it hangs, photograph the screen."
    sleep 3
    echo mem > /sys/power/state || true
    echo none > /sys/power/pm_test
    echo 0 > /sys/power/pm_print_times
    echo Y > /sys/module/printk/parameters/console_suspend
    dmesg -n 4
    echo "back: the ${2:-platform} stage works."
    ;;
  s2idle|deep)
    need_root
    echo "$1" > /sys/power/mem_sleep
    echo "mem_sleep=$1. Sleeping now: wake it with a key or the lid after ~30 s."
    sleep 2
    systemctl suspend
    ;;
  trace)
    need_root
    echo deep > /sys/power/mem_sleep
    echo 1 > /sys/power/pm_trace
    echo "pm_trace on, deep sleep. If it does not wake: hold power, boot, then run"
    echo "  macbook-suspend-test.sh result"
    sleep 2
    echo mem > /sys/power/state || true
    echo 0 > /sys/power/pm_trace
    echo "it woke up."
    ;;
  result)
    journalctl -k -b --no-pager | grep -iE 'Magic number|hash matches' || echo "no pm_trace data in this boot"
    ;;
  *) sed -n "2,/^set -euo/{/^set -euo/!p}" "$0"; exit 1 ;;
esac
