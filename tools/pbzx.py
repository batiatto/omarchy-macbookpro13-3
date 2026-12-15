#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Decode an Apple PBZX stream (pkg Payload) to stdout (a cpio archive).

Format: b'pbzx' + u64be flags, then repeated chunks of
u64be flags + u64be length + data. Data is an xz stream, or raw if it
does not start with the xz magic.
"""
import lzma
import struct
import sys


def main(path):
    out = sys.stdout.buffer
    with open(path, "rb") as f:
        if f.read(4) != b"pbzx":
            sys.exit("not a pbzx stream")
        (flags,) = struct.unpack(">Q", f.read(8))
        while flags & (1 << 24):
            hdr = f.read(16)
            if len(hdr) < 16:
                break
            flags, length = struct.unpack(">QQ", hdr)
            data = f.read(length)
            if data[:6] == b"\xfd7zXZ\x00":
                out.write(lzma.decompress(data, format=lzma.FORMAT_XZ))
            else:
                out.write(data)


if __name__ == "__main__":
    main(sys.argv[1])
