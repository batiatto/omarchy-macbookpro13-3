#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Read-only: ask the T1 (in recovery) for its status. Writes nothing.
# Hides unique identifiers (ECID, serial, nonces).
W="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)/work"
LD_LIBRARY_PATH="$W/prefix/lib" "$W/prefix/bin/irecovery" -q \
  | grep -E '^(CPID|CPRV|BDID|MODE|SRTG|PRODUCT|MODEL|IBFL|NONC|SNON)' \
  | sed -E 's/^(NONC|SNON): .*/\1: (present)/'
