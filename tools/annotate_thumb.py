#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Annotate llvm-objdump thumbv7 Mach-O disassembly with string references.

Resolves movw/movt + `add rX, pc` sequences to addresses and prints the
C string or CFString they point at. Usage: annotate_thumb.py BINARY ASM
"""
import re
import struct
import sys

TEXT_VM, TEXT_OFF = 0x4000, 0x0
DATA_VM, DATA_OFF = 0x2C000, 0x28000
CFSTR_START, CFSTR_SIZE = 0x2D54C, 0x24B0


def main(binpath, asmpath):
    blob = open(binpath, "rb").read()

    def off(va):
        if DATA_VM <= va < DATA_VM + 0x8000:
            return va - DATA_VM + DATA_OFF
        if TEXT_VM <= va < TEXT_VM + 0x28000:
            return va - TEXT_VM + TEXT_OFF
        return None

    def cstr(va):
        o = off(va)
        if o is None:
            return None
        end = blob.find(b"\0", o, o + 300)
        if end <= o:
            return None
        s = blob[o:end]
        if all(32 <= c < 127 or c in (9, 10) for c in s) and len(s) >= 2:
            return s.decode()
        return None

    cfstr = {}
    for va in range(CFSTR_START, CFSTR_START + CFSTR_SIZE, 16):
        o = off(va)
        _isa, _flags, ptr, _ln = struct.unpack("<IIII", blob[o:o + 16])
        s = cstr(ptr)
        if s is not None:
            cfstr[va] = s

    lo, hi = {}, {}
    line_re = re.compile(r"^\s*([0-9a-f]+):\t[0-9a-f ]+\t(\S+)\t?(.*)$")
    for line in open(asmpath):
        line = line.rstrip("\n")
        m = line_re.match(line)
        note = ""
        if m:
            addr = int(m.group(1), 16)
            op, args = m.group(2), m.group(3)
            mm = re.match(r"(r\d+|lr|ip), #(-?0x[0-9a-f]+|-?\d+)", args)
            if op.startswith("movw") and mm:
                lo[mm.group(1)] = int(mm.group(2), 0) & 0xFFFF
                hi.pop(mm.group(1), None)
            elif op.startswith("movt") and mm:
                hi[mm.group(1)] = int(mm.group(2), 0) & 0xFFFF
            elif op.startswith("add"):
                ma = re.match(r"(r\d+), pc$", args)
                if ma and ma.group(1) in lo:
                    r = ma.group(1)
                    tgt = ((hi.get(r, 0) << 16) | lo[r]) + addr + 4
                    tgt &= 0xFFFFFFFF
                    if tgt in cfstr:
                        note = '  ; @"%s"' % cfstr[tgt]
                    else:
                        s = cstr(tgt)
                        if s:
                            note = '  ; "%s"' % s
                        else:
                            o = off(tgt)
                            if o is not None and DATA_VM <= tgt:
                                ptr = struct.unpack("<I", blob[o:o + 4])[0]
                                if ptr in cfstr:
                                    note = '  ; *@"%s"' % cfstr[ptr]
                                else:
                                    note = "  ; [0x%x]" % tgt
                            else:
                                note = "  ; 0x%x" % tgt
        print(line + note)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
