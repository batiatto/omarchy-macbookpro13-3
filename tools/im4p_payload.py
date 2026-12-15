#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write the raw payload (OCTET STRING) of an IM4P file to stdout."""
import sys


def read_len(b, i):
    n = b[i]
    i += 1
    if n < 0x80:
        return n, i
    k = n & 0x7F
    return int.from_bytes(b[i:i + k], "big"), i + k


def main(path):
    b = open(path, "rb").read()
    assert b[0] == 0x30
    _, i = read_len(b, 1)          # outer SEQUENCE
    while i < len(b):
        tag = b[i]
        ln, j = read_len(b, i + 1)
        if tag == 0x04:            # first OCTET STRING = payload
            sys.stdout.buffer.write(b[j:j + ln])
            return
        i = j + ln
    sys.exit("no payload")


if __name__ == "__main__":
    main(sys.argv[1])
