#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Automatic keyboard backlight from the MacBook's ambient light sensor.

The sensor sits in the T1 (an HID sensor on USB, shown as iio "als"). Dark room ->
keyboard lit, bright light -> off, with smoothing and hysteresis.

Respects you and Omarchy:
  * change the brightness yourself (or let the lock screen turn it off) and it backs
    off for 10 minutes, or until the room light changes a lot (3x), whichever is first;
  * if the sensor goes away (suspend, T1 reconnecting) it waits for it.

  sudo macbook-als.py install [--max N] [--dark LUX] [--bright LUX]
  sudo macbook-als.py remove
  macbook-als.py status
  macbook-als.py run [...]        (what the service runs)
"""
import argparse, glob, math, os, shutil, subprocess, sys, time

SELF = "/usr/local/sbin/macbook-als"
UNIT = "/etc/systemd/system/macbook-als.service"
PAUSE = 600          # seconds to leave a manual change alone
STEP_DELAY = 0.03    # fade speed


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return None


def als_path():
    for d in glob.glob("/sys/bus/iio/devices/iio:device*"):
        if read(d + "/name") == "als" and os.path.exists(d + "/in_illuminance_raw"):
            return d
    return None


def kbd_path():
    found = glob.glob("/sys/class/leds/*kbd_backlight*")
    return found[0] if found else None


def lux(d):
    raw = read(d + "/in_illuminance_raw")
    if raw is None:
        return None
    scale = float(read(d + "/in_illuminance_scale") or 1)
    offset = float(read(d + "/in_illuminance_offset") or 0)
    return max(0.0, (float(raw) + offset) * scale)


def target(lx, a):
    """Log-scale map: <= dark lux -> max, >= bright lux -> 0."""
    lo, hi = math.log(a.dark), math.log(a.bright)
    t = (hi - math.log(max(lx, 0.1))) / (hi - lo)
    t = min(1.0, max(0.0, t))
    level = round(a.max * t)
    return level if level >= a.max * 0.08 else 0   # no barely-lit glow


def log(msg):
    print(msg, flush=True)


def write(kbd, v):
    with open(kbd + "/brightness", "w") as f:
        f.write(str(int(v)))


def fade(kbd, cur, new):
    step = 1 if new > cur else -1
    jump = max(1, abs(new - cur) // 20)
    v = cur
    while v != new:
        v = new if abs(new - v) <= jump else v + step * jump
        write(kbd, v)
        time.sleep(STEP_DELAY)


def run(a):
    smooth = None
    last_set = None          # what we wrote last
    paused_until = 0.0
    ref_lux = None           # room light when someone else last changed it
    while True:
        time.sleep(1)
        als, kbd = als_path(), kbd_path()
        if not als or not kbd:
            smooth, last_set = None, None
            continue
        lx = lux(als)
        cur = read(kbd + "/brightness")
        if lx is None or cur is None:
            continue
        cur = int(cur)
        smooth = lx if smooth is None else smooth * 0.5 + lx * 0.5
        now = time.monotonic()

        if last_set is not None and cur != last_set:     # someone else changed it
            last_set = cur
            log(f"brightness changed to {cur} by someone else at {smooth:.0f} lux: "
                f"pausing {PAUSE // 60} min or until the light changes 3x")
            paused_until, ref_lux = now + PAUSE, smooth
            continue
        if paused_until:
            ratio = (smooth + 5) / (ref_lux + 5)
            if now < paused_until and 1 / 3 < ratio < 3:
                continue
            log("automatic again (" + ("pause over" if now >= paused_until else f"light now {smooth:.0f} lux") + ")")
            paused_until = 0.0

        want = target(smooth, a)
        if last_set is None:
            last_set = cur
        if abs(want - cur) >= max(6, a.max * 0.06) or (want == 0) != (cur == 0):
            log(f"{smooth:.0f} lux -> brightness {cur} -> {want}")
            fade(kbd, cur, want)
            last_set = want


def status():
    als, kbd = als_path(), kbd_path()
    print(f"sensor: {als or 'not found'}" + (f"  {lux(als):.0f} lux" if als else ""))
    print(f"keyboard: {kbd or 'not found'}" +
          (f"  {read(kbd + '/brightness')}/{read(kbd + '/max_brightness')}" if kbd else ""))
    r = subprocess.run(["systemctl", "is-active", "macbook-als.service"], capture_output=True, text=True)
    print(f"service: {r.stdout.strip()}")


def install(a):
    if os.geteuid() != 0:
        sys.exit("run with sudo")
    shutil.copy(os.path.realpath(__file__), SELF)
    os.chmod(SELF, 0o755)
    with open(UNIT, "w") as f:
        f.write("[Unit]\nDescription=MacBook: keyboard backlight from the ambient light sensor\n"
                "After=multi-user.target\n\n[Service]\n"
                f"ExecStart={SELF} run --max {a.max} --dark {a.dark} --bright {a.bright}\n"
                "Restart=always\nRestartSec=5\n\n[Install]\nWantedBy=multi-user.target\n")
    subprocess.run(["systemctl", "daemon-reload"], check=True)
    subprocess.run(["systemctl", "enable", "macbook-als.service"], check=True)
    subprocess.run(["systemctl", "restart", "macbook-als.service"], check=True)
    time.sleep(3)
    status()


def remove():
    if os.geteuid() != 0:
        sys.exit("run with sudo")
    subprocess.run(["systemctl", "disable", "--now", "macbook-als.service"])
    for p in (UNIT, SELF):
        if os.path.exists(p):
            os.remove(p)
    subprocess.run(["systemctl", "daemon-reload"])


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("cmd", nargs="?", default="status", choices=["install", "remove", "status", "run"])
    p.add_argument("--max", type=int, default=255, help="brightness in the dark (0-255, default 255)")
    p.add_argument("--dark", type=float, default=10, help="lux at or below which it is fully on")
    p.add_argument("--bright", type=float, default=200, help="lux at or above which it is off")
    a = p.parse_args()
    {"install": lambda: install(a), "remove": remove, "status": status, "run": lambda: run(a)}[a.cmd]()


if __name__ == "__main__":
    main()
