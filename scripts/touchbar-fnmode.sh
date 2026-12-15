#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Touch Bar Fn mode, live and persistent.
#   0 = only F1-F12   1 = media by default (Fn -> F-keys)
#   2 = F1-F12 by default (Fn -> media)   3 = only media
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
MODE="${1:-2}"
case "$MODE" in 0|1|2|3) ;; *) echo "mode must be 0-3"; exit 1;; esac
CONF=/etc/modprobe.d/apple-touchbar.conf

# persistent
sed -i '/^options apple_touchbar fnmode=/d' "$CONF"
echo "options apple_touchbar fnmode=$MODE" >> "$CONF"

# live
for d in /sys/bus/hid/drivers/apple-touchbar/0003:*; do
  [ -w "$d/fnmode" ] && echo "$MODE" > "$d/fnmode"
done

echo "config:"; grep -v '^#' "$CONF" | sed 's/^/  /'
echo "live fnmode: $(cat /sys/bus/hid/drivers/apple-touchbar/0003:*/fnmode | head -1)"
