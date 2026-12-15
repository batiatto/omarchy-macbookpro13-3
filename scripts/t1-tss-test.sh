#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Read-only toward the T1: asks Apple's signing server (TSS) whether it will
# still sign EmbeddedOS 3.0 (14Y901) for this T1. Sends nothing to the chip.
# The signed ticket is kept in a root-only folder; identifiers are hidden.
set -uo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
W="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)/work"
PRIV=/var/lib/t1-touchbar/private
FW="$W/firmware/usr/standalone/firmware/iBridge1_1Customer.bundle/Contents/Resources"
install -d -o root -g root -m 700 /var/lib/t1-touchbar "$PRIV" "$PRIV/tss-test"
LOG="$PRIV/tss-test.private.log"
install -m 600 /dev/null "$LOG"

LD_LIBRARY_PATH="$W/prefix/lib" "$W/idevicerestore/src/idevicerestore" \
  -y -t --variant 'Customer Boot' -C "$PRIV/tss-test" "$FW" >"$LOG" 2>&1
rc=$?
find "$PRIV/tss-test" -type f -exec chmod 600 {} +

echo "exit code: $rc"
# Only whitelisted, non-identifying lines.
grep -E 'Found device|Identified device|Matched SupportedProductTypeIDs|Variant|Product Version|Build|Received SHSH|SHSH saved|SHSH .* already|ERROR|Unable|could not|TSS|status' "$LOG" \
  | grep -viE 'ECID|nonce|serial|[0-9a-f]{16,}' \
  | sed -E "s#'[^']*\.shsh'#'(saved in $PRIV/tss-test)'#"
