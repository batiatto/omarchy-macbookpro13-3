#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Probe the T1 Touch Bar display interface (USB config 2, interface 3,
class 0x10) with the appletbdrm protocol, from userspace via libusb.
  sudo tb-display-probe.py            GINF: dump raw reply, guess geometry
  sudo tb-display-probe.py draw W H   also paint test stripes, W x H native
Requires the T1 already in configuration 2 (tb-display-experiment.sh try)."""
import ctypes as C
import struct
import sys
import time

VID, PID, IFACE, EP_OUT, EP_IN = 0x05AC, 0x8600, 3, 0x02, 0x85
lib = C.CDLL("libusb-1.0.so.0")
lib.libusb_open_device_with_vid_pid.restype = C.c_void_p
lib.libusb_open_device_with_vid_pid.argtypes = [C.c_void_p, C.c_uint16, C.c_uint16]
for f in ("libusb_claim_interface", "libusb_release_interface",
          "libusb_set_auto_detach_kernel_driver", "libusb_get_configuration"):
    getattr(lib, f).argtypes = [C.c_void_p, C.c_void_p if f == "libusb_get_configuration" else C.c_int]
lib.libusb_bulk_transfer.argtypes = [C.c_void_p, C.c_ubyte, C.c_void_p, C.c_int,
                                     C.POINTER(C.c_int), C.c_uint]


def tag(s):
    return struct.unpack("<I", s[::-1].encode())[0]  # 'GINF' -> 0x47494e46


GINF, REDY, CLRD, UDCL = tag("GINF"), tag("REDY"), tag("CLRD"), tag("UDCL")


def hexdump(b):
    for i in range(0, len(b), 16):
        ch = b[i:i + 16]
        print("   %04x  %-48s %s" % (i, " ".join("%02x" % x for x in ch),
                                     "".join(chr(x) if 32 <= x < 127 else "." for x in ch)))


class Dev:
    def __init__(self):
        self.ctx = C.c_void_p()
        assert lib.libusb_init(C.byref(self.ctx)) == 0
        self.h = lib.libusb_open_device_with_vid_pid(self.ctx, VID, PID)
        if not self.h:
            sys.exit("cannot open 05ac:8600 (run with sudo)")
        cfg = C.c_int()
        lib.libusb_get_configuration(self.h, C.byref(cfg))
        if cfg.value != 2:
            sys.exit("T1 is in config %d; run tb-display-experiment.sh try first" % cfg.value)
        lib.libusb_set_auto_detach_kernel_driver(self.h, 1)
        r = lib.libusb_claim_interface(self.h, IFACE)
        if r:
            sys.exit("claim interface failed: %d" % r)

    def out(self, data):
        buf = C.create_string_buffer(bytes(data), len(data))
        n = C.c_int()
        r = lib.libusb_bulk_transfer(self.h, EP_OUT, buf, len(data), C.byref(n), 2000)
        return r, n.value

    def inp(self, size=4096, timeout=2000):
        buf = C.create_string_buffer(size)
        n = C.c_int()
        r = lib.libusb_bulk_transfer(self.h, EP_IN, buf, size, C.byref(n), timeout)
        return r, buf.raw[:n.value]

    def close(self):
        lib.libusb_release_interface(self.h, IFACE)


def simple(msg):
    # appletbdrm_msg_simple_request: header(2,0x1512,0,0,size=16) msg unk[8] size
    return struct.pack("<HHIII", 2, 0x1512, 0, 0, 16) + struct.pack("<I8sI", msg, b"", 16)


def read_reply(d, label):
    for _ in range(3):
        r, b = d.inp()
        if r:
            print("  %s: read error %d" % (label, r))
            return None
        m = struct.unpack_from("<I", b, 16)[0] if len(b) >= 20 else 0
        print("  %s: %d bytes, msg=%r" % (label, len(b), struct.pack("<I", m)[::-1]))
        hexdump(b)
        if m != REDY:
            return b
    return None


def guess(b):
    print("  candidate u32 fields (offset: value):")
    for off in range(0, len(b) - 3):
        v = struct.unpack_from("<I", b, off)[0]
        if 20 <= v <= 4096 or v == 0x52474241:
            print("    %2d: %d%s" % (off, v, "  <- 'RGBA' pixel format" if v == 0x52474241 else ""))
    for off in range(len(b)):
        if b[off] in (24, 32):
            print("    byte %2d = %d (bits per pixel?)" % (off, b[off]))


def pattern(w, h):
    """left half red, right half blue, white square in the top-left corner
    (half the height), green square in the bottom-right corner. BGR888."""
    px = bytearray(w * h * 3)
    for y in range(h):
        row = bytearray()
        for x in range(w):
            if x < h and y < h // 2:
                c = (255, 255, 255)
            elif x >= w - h and y >= h // 2:
                c = (0, 255, 0)
            elif x < w // 2:
                c = (0, 0, 255)
            else:
                c = (255, 0, 0)
            row += bytes(c)
        px[y * w * 3:(y + 1) * w * 3] = row
    return px


def send_frame(d, w, h, px):
    frame = struct.pack("<HHHHI", 0, 0, w, h, len(px)) + px
    ts = time.monotonic_ns()
    footer = bytearray(80)
    struct.pack_into("<I", footer, 0x0c, 0xfffe)
    struct.pack_into("<I", footer, 0x1c, 0x80001)
    struct.pack_into("<Q", footer, 0x20, ts)
    struct.pack_into("<I", footer, 0x34, 0x80002)
    struct.pack_into("<I", footer, 0x4c, 0xffff)
    body = struct.pack("<HB29s", 1, ts & 0xff, b"") + frame + footer
    total = (16 + len(body) + 15) // 16 * 16
    req = struct.pack("<HHIII", 2, 0x12, 9, 0, total - 16) + body
    req += bytes(total - len(req))
    return d.out(req)


def hold(d, w, h, seconds):
    px = pattern(w, h)
    t0 = time.time(); n = 0; replies = {}
    while time.time() - t0 < seconds:
        r, sent = send_frame(d, w, h, px)
        n += 1
        while True:
            rr, b = d.inp(timeout=100)
            if rr or not b:
                break
            k = (len(b), b[16:20][::-1] if len(b) >= 20 else b[:4])
            replies[k] = replies.get(k, 0) + 1
        time.sleep(0.2)
    print("  sent %d frames in %ds; replies (len, msg): %s" % (n, seconds, replies))


def draw(d, w, h):
    # appletbdrm_fb_request: header(16) unk_10 msg_id unk_13[29] frames footer(80) pad16
    bpp = 3
    px = bytearray(w * h * bpp)
    colors = [(0, 0, 255), (0, 255, 0), (255, 0, 0), (255, 255, 255), (0, 255, 255)]  # BGR
    for y in range(h):
        c = bytes(colors[(y * len(colors)) // h])
        px[y * w * bpp:(y + 1) * w * bpp] = c * w
    frame = struct.pack("<HHHHI", 0, 0, w, h, len(px)) + px
    ts = time.monotonic_ns()
    footer = bytearray(80)
    struct.pack_into("<I", footer, 0x0c, 0xfffe)
    struct.pack_into("<I", footer, 0x1c, 0x80001)
    struct.pack_into("<Q", footer, 0x20, ts)
    struct.pack_into("<I", footer, 0x34, 0x80002)
    struct.pack_into("<I", footer, 0x4c, 0xffff)
    body = struct.pack("<HB29s", 1, ts & 0xff, b"") + frame + footer
    total = (16 + len(body) + 15) // 16 * 16
    req = struct.pack("<HHIII", 2, 0x12, 9, 0, total - 16) + body
    req += bytes(total - len(req))
    r, n = d.out(req)
    print("  frame %dx%d: sent %d/%d bytes, r=%d" % (w, h, n, len(req), r))
    print("  frame timestamp: %d" % ts)


def drain(d, label, timeout=400):
    """read every pending packet until a read times out"""
    got = []
    while True:
        r, b = d.inp(timeout=timeout)
        if r or not b:
            break
        m = b[16:20][::-1] if len(b) >= 20 else b""
        print("  %s: packet %d bytes %s" % (label, len(b), ("msg=%r" % m) if m else ""))
        hexdump(b[:64])
        got.append(b)
    if not got:
        print("  %s: (nothing)" % label)
    return got


def dump_hid():
    import glob, os, pwd
    outdir = os.path.abspath("hid-desc")      # in the current directory
    os.makedirs(outdir, exist_ok=True)
    for h in glob.glob("/sys/bus/hid/devices/0003:05AC:8600.*"):
        data = open(h + "/report_descriptor", "rb").read()
        f = os.path.join(outdir, os.path.basename(h).replace(":", "_") + ".rdesc")
        open(f, "wb").write(data)
        if os.environ.get("SUDO_UID"):
            os.chown(f, int(os.environ["SUDO_UID"]), int(os.environ["SUDO_GID"]))
        print("  saved %s (%d bytes)" % (f, len(data)))
    if os.environ.get("SUDO_UID"):
        os.chown(outdir, int(os.environ["SUDO_UID"]), int(os.environ["SUDO_GID"]))


def main():
    print("== HID report descriptors")
    dump_hid()
    d = Dev()
    try:
        drain(d, "pending before start")
        print("== GINF"); print("  send:", d.out(simple(GINF)))
        drain(d, "after GINF")
        if len(sys.argv) == 4 and sys.argv[1] == "draw":
            print("== REDY"); print("  send:", d.out(simple(REDY)))
            drain(d, "after REDY")
            print("== CLRD"); print("  send:", d.out(simple(CLRD)))
            drain(d, "after CLRD")
            print("== draw")
            draw(d, int(sys.argv[2]), int(sys.argv[3]))
            drain(d, "after frame", timeout=1500)
        if len(sys.argv) == 4 and sys.argv[1] == "hold":
            print("== REDY"); print("  send:", d.out(simple(REDY)))
            drain(d, "after REDY")
            print("== hold pattern 10 s")
            hold(d, int(sys.argv[2]), int(sys.argv[3]), 10)
    finally:
        d.close()


main()
