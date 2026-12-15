#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# DKMS PRE_BUILD for snd_hda_macbookpro on Arch/Omarchy.
# 1. run upstream's installer in --dkms mode: fetch the matching kernel source,
#    extract sound/hda, apply the Apple CS8409 patches (no make, no install)
# 2. on kernels where codec->jacktbl is a linked list (7.3+), apply the port
set -e
K="$1"
V="${K%%-*}"
mkdir -p build
CACHE="${SND_CACHE:-/var/cache/snd_hda_macbookpro}"
if [ -s "$CACHE/linux-$V.tar.xz" ]; then
  cp "$CACHE/linux-$V.tar.xz" build/
fi
./install.cirrus.driver.sh -k "$K" --dkms
if [ -s "build/linux-$V.tar.xz" ] && [ ! -s "$CACHE/linux-$V.tar.xz" ]; then
  mkdir -p "$CACHE" && cp "build/linux-$V.tar.xz" "$CACHE/"
fi
if grep -q jacktbl_last "/usr/lib/modules/$K/build/include/sound/hda_codec.h"; then
  python3 -I ./snd-jacktbl-list.py build/hda/codecs/cirrus/cirrus_apple.h
  sed -i '1i #define CS8409_JACKTBL_LIST 1' build/hda/codecs/cirrus/cirrus_apple.h
fi
