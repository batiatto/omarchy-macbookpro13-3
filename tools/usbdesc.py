#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pretty-print raw USB descriptors (sysfs 'descriptors' file): all configs,
interfaces (class/subclass/protocol), endpoints and HID/class-specific sizes."""
import sys

CLASSES = {0x01: "Audio", 0x02: "CDC", 0x03: "HID", 0x05: "Physical", 0x06: "Image",
           0x08: "MassStorage", 0x0a: "CDC-Data", 0x0e: "Video", 0xef: "Misc",
           0xfe: "AppSpecific", 0xff: "Vendor"}


def main(path):
    b = open(path, "rb").read()
    i = 0
    while i + 2 <= len(b):
        ln, typ = b[i], b[i + 1]
        if ln == 0:
            break
        d = b[i:i + ln]
        if typ == 1:
            print("DEVICE vid=%04x pid=%04x class=%02x configs=%d" % (
                d[8] | d[9] << 8, d[10] | d[11] << 8, d[4], d[17]))
        elif typ == 2:
            print("\nCONFIG %d  interfaces=%d  attr=0x%02x  maxpower=%dmA" % (d[5], d[4], d[7], d[8] * 2))
        elif typ == 4:
            print("  IF %d alt %d  class=%02x(%s) sub=%02x proto=%02x eps=%d" % (
                d[2], d[3], d[5], CLASSES.get(d[5], "?"), d[6], d[7], d[4]))
        elif typ == 5:
            addr, attr, mps = d[2], d[3], d[4] | d[5] << 8
            kinds = ["control", "iso", "bulk", "interrupt"]
            print("     EP 0x%02x %s %s mps=%d interval=%d" % (
                addr, "IN " if addr & 0x80 else "OUT", kinds[attr & 3], mps, d[6]))
        elif typ == 0x21:
            print("     HID desc: report len=%d" % (d[7] | d[8] << 8 if ln >= 9 else -1))
        elif typ == 0x0b:
            print("  IAD first=%d count=%d class=%02x" % (d[2], d[3], d[4]))
        i += ln


if __name__ == "__main__":
    main(sys.argv[1])
