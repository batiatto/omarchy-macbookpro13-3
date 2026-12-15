#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Prepare everything needed, as a normal user (no root): clone the
# libimobiledevice stack at the tested commits, apply the T1 patches, build into
# a private prefix (work/prefix), download + verify + unpack Apple's T1 firmware,
# and fetch the kernel-7 Touch Bar driver.
set -euo pipefail
REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
W="$REPO/work"
P="$W/prefix"
mkdir -p "$W/logs" "$W/download" "$W/ext"
export PATH="$P/bin:$PATH"
export PKG_CONFIG_PATH="$P/lib/pkgconfig:$P/lib64/pkgconfig"
export LD_LIBRARY_PATH="$P/lib:$P/lib64"

# project commit configure-options
STACK=(
  "libplist              32428ab --without-cython"
  "libimobiledevice-glue da770a7"
  "libtatsu              60a39f3"
  "libirecovery          95dec3a --with-udevrulesdir=$P/lib/udev/rules.d"
  "libusbmuxd            93eb168"
  "libimobiledevice      fa0f791 --without-cython --enable-debug-code"
  "usbmuxd               3ded00c --without-systemd --with-udevrulesdir=$P/lib/udev/rules.d"
  "idevicerestore        540c352"
)

for entry in "${STACK[@]}"; do
  read -r proj commit opts <<<"$entry"
  echo "=== $proj @ $commit"
  if [ ! -d "$W/$proj" ]; then
    git clone -q "https://github.com/libimobiledevice/$proj.git" "$W/$proj"
    git -C "$W/$proj" checkout -q -b t1-activation "$commit"
    if [ -d "$REPO/patches/$proj" ]; then
      git -C "$W/$proj" -c user.name=t1 -c user.email=t1@localhost am -q "$REPO"/patches/"$proj"/*.patch
      echo "    patches applied: $(ls "$REPO/patches/$proj" | wc -l)"
    fi
  fi
  cd "$W/$proj"
  # shellcheck disable=SC2086
  [ -f Makefile ] || ./autogen.sh --prefix="$P" $opts >"$W/logs/$proj.configure.log" 2>&1
  make -j"$(nproc)" >"$W/logs/$proj.make.log" 2>&1
  make install >"$W/logs/$proj.install.log" 2>&1
  echo "    built"
done

echo "=== Apple T1 firmware (EmbeddedOS 3.0, 14Y901)"
PKG="$W/download/EmbeddedOSFirmware.pkg"
URL='https://swcdn.apple.com/content/downloads/22/59/001-72525-A_7H83CSQW4K/p9dd3a0vdtdssud9qlxd4i73pn389rxugu/EmbeddedOSFirmware.pkg'
SHA=0c97ab746ec635b34b1bdea4e4722cd0173443e2ba6ede54cc6af3b5e220d230
[ -s "$PKG" ] || curl -fL "$URL" -o "$PKG"
printf '%s  %s\n' "$SHA" "$PKG" | sha256sum --check
if [ ! -d "$W/firmware/usr" ]; then
  rm -rf "$W/pkg-x" && mkdir -p "$W/pkg-x" "$W/firmware"
  (cd "$W/pkg-x" && bsdtar -xf "$PKG")
  (cd "$W/firmware" && python3 -I "$REPO/tools/pbzx.py" "$W/pkg-x/Payload" | cpio -idm --no-absolute-filenames 2>/dev/null)
fi
ls "$W/firmware/usr/standalone/firmware/iBridge1_1Customer.bundle/Contents/Resources/BuildManifest.plist" >/dev/null
echo "    firmware ready"

echo "=== Touch Bar driver (AJ-dev-i60/t1-touchbar)"
if [ ! -d "$W/ext/t1-touchbar" ]; then
  git clone -q https://github.com/AJ-dev-i60/t1-touchbar.git "$W/ext/t1-touchbar"
  git -C "$W/ext/t1-touchbar" checkout -q 20d65c7
fi
echo "    driver source ready"
echo
echo "Done. Next: sudo $REPO/scripts/t1-status.sh"
