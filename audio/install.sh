#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Speakers + mic for Cirrus Logic CS8409 MacBook Pros (MacBookPro13,x / 14,x).
# Installs davidjo/snd_hda_macbookpro through DKMS with a port to kernels whose
# codec->jacktbl is a linked list (7.3+). The DKMS source is a real copy in
# /usr/src (not a symlink to a clone that can disappear), so it rebuilds on
# kernel updates (needs internet then: it fetches that kernel's source).
# Takes effect after a reboot.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
UPSTREAM=https://github.com/davidjo/snd_hda_macbookpro.git
COMMIT=1931615          # tested on kernel 7.3.6-17-omarchy
NAME=snd_hda_macbookpro
VER=0.1
DEST=/usr/src/$NAME-$VER
K=$(uname -r)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

[ -d "/usr/lib/modules/$K/build" ] || { echo "kernel headers for $K missing (linux-omarchy-headers on Omarchy)"; exit 1; }

echo "==> fetching $NAME @ $COMMIT"
git clone -q "$UPSTREAM" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
cp "$HERE/dkms.conf" "$HERE/dkms-prebuild.sh" "$HERE/snd-jacktbl-list.py" "$WORK/src/"
chmod +x "$WORK/src/dkms-prebuild.sh"

echo "==> removing any previous install"
dkms remove -m $NAME -v $VER --all >/dev/null 2>&1 || true
rm -rf "/var/lib/dkms/$NAME"
if [ -L "$DEST" ] || [ -e "$DEST" ]; then rm -rf "$DEST"; fi

echo "==> real copy of the source in $DEST"
install -d "$DEST"
tar -C "$WORK/src" --exclude=.git -cf - . | tar -C "$DEST" -xf -
chown -R root:root "$DEST"

echo "==> DKMS build + install for $K (downloads the kernel source once, ~160 MB)"
dkms add -m $NAME -v $VER
dkms build -m $NAME -v $VER -k "$K" 2>&1 | tail -3
dkms install -m $NAME -v $VER -k "$K" --force 2>&1 | tail -3
depmod -a "$K"

dkms status -m $NAME
echo "module that will load: $(modinfo -k "$K" -n snd_hda_codec_cs8409)"
echo "Reboot to switch to the new driver."
