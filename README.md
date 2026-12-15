# MacBook Pro 13,3 (15-inch, 2016) on Omarchy

Everything needed to make a **MacBookPro13,3** (15-inch, Late 2016, **A1707**) a fully working
[Omarchy](https://omarchy.org/) machine, using only open-source code, plus Apple's own T1 firmware
downloaded from Apple. The centrepiece brings the **Touch Bar (Apple T1)** back to life from
Linux alone, even after macOS was wiped and the T1 is stuck in recovery (`05ac:1281`).

| Hardware | Status on Omarchy | How |
|---|---|---|
| Touch Bar (T1) | ✅ works, even after macOS was wiped | [T1 restore](#procedure), then Apple's strip or `tb` |
| FaceTime HD camera | ✅ (it is behind the T1) | comes back with the T1 restore |
| Custom Touch Bar | ✅ media keys, Fn → F1–F12, carousel, video | [`tb`](#your-own-touch-bar-tb-images-video-custom-keys) |
| Speakers and microphone | ✅ | [`audio/`](#bonus-speakers-and-microphone-cirrus-cs8409) |
| Intel GPU for the internal display, AMD powered off | ✅ less heat, more battery | [`scripts/macbook-gpu.sh`](#intel-gpu-instead-of-the-amd-radeon) |
| Suspend (sleep / lid close) | ✅ with the fix; ⚠️ the Touch Bar stays dark until the next reboot | [`scripts/macbook-suspend-fix.sh`](#suspend-sleep) |
| Hibernation | ❌ hangs while entering it | — |
| SSD TRIM through LUKS | ✅ with the script (off by default) | [`scripts/macbook-trim.sh`](#ssd-trim) |
| Automatic keyboard backlight (T1 light sensor) | ✅ with the script | [`scripts/macbook-als.py`](#automatic-keyboard-backlight) |
| Bluetooth firmware patch, Wi-Fi `clm_blob` | ➖ left out on purpose (closed Broadcom files) | [why](#left-out-on-purpose) |
| Keyboard, trackpad, keyboard backlight, Wi-Fi, Bluetooth, Thunderbolt 3, NVMe | ✅ work out of the box | — |
| Touch ID | ❌ not possible on Linux (lives inside the T1's secure enclave) | — |

> **Built and tested on [Omarchy](https://omarchy.org/)** (Arch Linux + Hyprland):
> Omarchy `4.6.1`, kernel `7.3.6-17-omarchy`, on a **MacBookPro13,3** (15-inch, Late 2016, A1707),
> with Apple EmbeddedOS 3.0 (`14Y901`), December 2026.
> The scripts use Arch package names and Omarchy's layout (EFI partition on `/boot`, Limine).
> Other distros should work with the equivalent packages, but have not been tested.
Other T1 models whose T1 reports **CPID `0x8002` / BDID `0x12` (`x619ap`)** should behave the
same; check yours with `scripts/t1-status.sh` before doing anything.

## Why the Touch Bar is dead

The T1 has no firmware in ROM. macOS keeps it on the EFI partition, in
`EFI/APPLE/EMBEDDEDOS/` (`combined.memboot`, `FDRData`, `version.plist`), and the Mac's firmware
loads it at every power-on. Installing Linux over the whole disk deletes that folder, so the T1
sits in recovery mode and no driver can help:

```
05ac:1281  Apple Mobile Device (Recovery Mode)   <- dead Touch Bar, no webcam
05ac:8600  iBridge                               <- what you want
```

The usual fix is to install macOS on an external drive and let it re-provision the T1. This
repository does it **from Linux**: it restores the T1 firmware with patched
[libimobiledevice](https://libimobiledevice.org/) tools, has Apple's servers personalize it for
your chip, boots it, and installs it on the EFI partition so it survives reboots.

## What is (and is not) in this repo

- `patches/` — patches for `libirecovery`, `usbmuxd` and `idevicerestore` (T1 device entry,
  T1-only restore, in-memory FDR, saving the personalized boot image, the final memboot step).
- `scripts/` — setup, every stage of the procedure, Touch Bar driver install, persistence.
- `tools/` — small helpers (PBZX decoder, IM4P payload extractor, a Thumb disassembly annotator
  used to find out how the T1 restore daemon picks its FDR client) and the Touch Bar display
  probes (`tb-display-probe.py`, `tb-display-experiment.sh`, `usbdesc.py`).
- `tb/` — `tb`, your own Touch Bar: media keys, Fn → F1–F12, carousel, images, video.
- `audio/` — speakers and microphone (Cirrus CS8409) for kernel 7.3+.

The kernel drivers themselves are fetched from upstream at tested commits:
[AJ-dev-i60/t1-touchbar](https://github.com/AJ-dev-i60/t1-touchbar) `20d65c7` (by `scripts/setup.sh`)
and [davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro) `1931615`
(by `audio/install.sh`). Both are installed with DKMS, so they rebuild on kernel updates.

**Not included, on purpose:** Apple's firmware (the setup downloads it from Apple and checks its
SHA-256) and anything device-specific. `FDRData`, `combined.memboot` and AP tickets are bound to
**one** physical T1 and contain its identity. **Never share yours or use someone else's.**

## Requirements

- A T1 MacBook Pro running Omarchy (tested) or another Linux, with kernel headers for the
  running kernel (`linux-omarchy-headers` on Omarchy), `base-devel`, `git`,
  `autoconf`, `automake`, `libtool`, `pkgconf`, `libusb`, `openssl`, `curl`, `libzip`,
  `readline`, `cpio`, `bsdtar`, `python3`, `dkms`, and `acpi_call-dkms` (Arch names).
- Internet access (Apple's signing server and FDR servers are contacted).
- AC power, and no suspend while a stage is running.
- **No system `usbmuxd` running** (stop it first if you have one).
- Optional extras: `tb` needs `ffmpeg`, `imagemagick`, `librsvg` (only to rebuild the slides),
  `libusb` and a Nerd Font (`ttf-jetbrains-mono-nerd`; Omarchy ships it). Audio needs `wget`,
  `patch` and the kernel headers, plus internet access when the kernel is updated, because it
  downloads that kernel's source.

## Procedure

Every stage prints only whitelisted, non-identifying lines. Private files and full logs go to
`/var/lib/t1-touchbar/private` (root only).

```bash
git clone https://github.com/batiatto/omarchy-macbookpro13-3.git
cd omarchy-macbookpro13-3

scripts/setup.sh                      # as your user: build tools, fetch + verify firmware, fetch driver

sudo scripts/t1-status.sh             # read-only: CPID 0x8002, BDID 0x12, MODE: Recovery
sudo scripts/t1-tss-test.sh           # read-only: does Apple still sign 14Y901 for your T1?
sudo scripts/t1-prep.sh               # installs acpi_call, checks the T1 reset method (FRST)

sudo scripts/t1-activate.sh pass-a    # restore T1 firmware, create FDRData (identity)
sudo scripts/t1-activate.sh pass-b    # restore again replaying FDRData, save image + ticket
sudo scripts/t1-activate.sh phase14   # boot the saved image -> 05ac:8600, webcam is back

sudo scripts/t1-touchbar-install.sh   # Touch Bar driver (DKMS), loaded live -> the bar lights up
sudo scripts/t1-persist.sh            # copy the proven files to EFI + load the driver at boot
```

Then reboot. The Mac firmware loads the T1 from the EFI partition and the driver starts late in
boot.

**Back up your personal T1 files now.** `FDRData` and `combined.preflight.memboot` are unique to
your chip. If they are lost (for example, a reinstall wipes the EFI partition), you must repeat the
restore, which only works for as long as Apple still signs the firmware. Keep an encrypted copy
off the machine, and never publish it:

```bash
sudo tar -C /var/lib/t1-touchbar -czf - private | gpg -c -o ~/t1-private-backup.tar.gz.gpg
# restore later: gpg -d t1-private-backup.tar.gz.gpg | sudo tar -C /var/lib/t1-touchbar -xzf -
#                then: sudo scripts/t1-persist.sh
```

**Then pick what the bar shows** (all optional):

| You want | Run |
|---|---|
| Apple's standard strip, F-keys by default | `sudo scripts/touchbar-fnmode.sh 2` ([details](#customizing-the-touch-bar)) |
| Your own bar: media keys, Fn → F1–F12, carousel, video | `sudo tb/setup-tb.sh` ([details](#your-own-touch-bar-tb-images-video-custom-keys)) |
| Working speakers and microphone | `sudo audio/install.sh`, then reboot ([details](#bonus-speakers-and-microphone-cirrus-cs8409)) |

The Fn-mode settings only apply to Apple's strip. `tb` replaces it.

Stop at any stage that does not report success. Nothing is written to the EFI partition until
`t1-persist.sh`, and that only runs after the image has booted live.

## What each stage does

| Stage | Talks to the T1 | Persistent change |
|---|---|---|
| `t1-status.sh`, `t1-tss-test.sh` | reads only | none |
| `t1-prep.sh` | no | installs `acpi_call` |
| `t1-activate.sh frst` | resets the T1 only (`\_SB.PCI0.XHC1.RHUB.ASOC.FRST`) | none |
| `pass-a` / `pass-b` | restores T1 firmware (its own NOR) | T1 NOR; private files |
| `phase14` | boots the saved image from RAM | `auto-boot=false` in T1 NVRAM |
| `t1-touchbar-install.sh` | driver | DKMS module, modprobe + udev config |
| `t1-persist.sh` | no | `EFI/APPLE/EMBEDDEDOS/*`, systemd service |

The T1 has an unerasable boot ROM, so a failed stage leaves it in recovery, where you can simply
try again. The ACPI method `SOCW(1)` **hard-freezes these machines**: nothing here calls it, and the
driver is configured with `skip_acpi_power=1`.

## How it works (the interesting parts)

1. **Device and manifest.** `libirecovery` gets an `iBridge1,1` / `x619ap` entry. The T1
   `BuildManifest.plist` lists `SupportedProductTypeIDs` (`BDID<<24 | CPID` = `0x12008002`) instead
   of product names, and its identity has no `OS` filesystem; `idevicerestore` is taught both.
2. **Restore ramdisk.** Boot-args come from `IDEVICERESTORE_RESTORE_BOOT_ARGS`
   (`rd=md0 -restore IOUSBDeviceController-configuration=standardMuxOnly`). `usbmuxd`'s libusb
   hotplug filter is opened to any device class so it sees the restore-mode T1.
3. **T1-only restore options.** `ApBootstrapOnly=false`, `PersonalizedDuringPreflight=true`,
   `FlashNOR=true`, no system image, no partitions, no baseband.
4. **In-memory FDR.** `restored_external` on the T1 ramdisk uses a `Memory` FDR client (instead
   of `Local`, which needs a writable filesystem and fails with `AMSupportMakeDirectory failed`)
   **only if the restore options contain the key `FDRMemoryStorePath`**. That was found by
   disassembling `restored_external`. The T1 then hands its identity to the host in
   `FDRMemoryCommit` (`Arguments.FDRMemoryStoreData`), which is saved as `FDRData`; pass B sends it
   back as `FDRMemoryStoreData` in the `RootTicket` reply.
5. **Preflight pair.** From the same TSS response used by the restore, the personalized
   `OSRamdisk`, `KernelCache`, `DeviceTree` and `SEP` are concatenated (no `2GMI` wrapper) into
   `combined.memboot`, and the matching `ApImg4Ticket` is saved.
6. **Phase 14.** `auto-boot=false` + `saveenv`, send the ticket (`ticket`), upload the image,
   `setenv boot-args rd=md0`, then a blind `memboot` with USB `bRequest=1`.

All of it is opt-in via environment variables; see `patches/idevicerestore/` and `src/t1.h` in
the patched tree.

## Customizing the Touch Bar

The T1 firmware draws Apple's standard strip (Esc, brightness, volume, media, F1–F12). The driver
lets you choose what it shows by default and when it turns off.

**Fn mode**, live and persistent (`/etc/modprobe.d/apple-touchbar.conf`):

```bash
sudo scripts/touchbar-fnmode.sh 2   # F1-F12 by default, hold Fn for brightness/volume/media
sudo scripts/touchbar-fnmode.sh 1   # media by default, hold Fn for F1-F12 (driver default, like macOS)
sudo scripts/touchbar-fnmode.sh 0   # only F1-F12
sudo scripts/touchbar-fnmode.sh 3   # only media keys
```

**Timeouts** (seconds): add `idle_timeout=` (turn off; `-1` = never) and `dim_timeout=`
(`-2` = automatic) to the same `options apple_touchbar` line, or write them live to
`/sys/bus/hid/drivers/apple-touchbar/0003:*/`. The default is off after 300 s, and any key or touch
wakes it.

## Your own Touch Bar: `tb` (images, video, custom keys)

The T1 has a second USB configuration ("config 2") in which the Touch Bar is a **plain
2170×60 display** plus a touch panel. Apple's strip does not exist there; you draw every pixel.
`tb/tb` drives it from userspace (libusb, no kernel driver), with ffmpeg doing the rendering.

![tb preview](tb/assets/preview.png)

```bash
sudo tb/setup-tb.sh          # install + enable tb.service (replaces Apple's strip, survives reboot)
```

The always-on service (`tb daemon`):

- **Media controls** by default: esc | brightness −/+ | keyboard backlight −/+ | ⏮ ⏯ ⏭ | mute vol− vol+
  (holding a key auto-repeats; Omarchy already binds all these keys)
- **Fn** toggles to **esc | F1 … F12** and back
- after **20 s idle** (no keyboard, trackpad or Touch Bar input) a **carousel** of logos/text
  slides by; any input brings the controls back (`IDLE=30 sudo tb/setup-tb.sh` to change it)
- **ESC is always there** and always works, including during the carousel

One-off commands (they pause the service while running):

```bash
sudo tb play video.mp4 --loop     # any video/GIF ffmpeg reads, ESC stays on the left
sudo tb image picture.png
sudo tb text "hello from Linux"   # scrolling text
sudo tb carousel                  # the carousel only
sudo tb test                      # test pattern
sudo tb touch                     # raw touch events, for calibration
sudo tb restore                   # back to Apple's strip (until next boot)
```

Edit the slides in `tb/build-assets.sh` and re-run it, then `sudo tb/setup-tb.sh`.

**How the display works** (found with `tools/tb-display-probe.py`): the protocol is the one the
kernel's `appletbdrm` uses for T2 Macs (`GINF`, `REDY`, `CLRD`, frame request with footer,
`UDCL` acknowledgement) on interface 3 of config 2. The differences on the T1: right after the
configuration switch it sends an extra message, which makes the unmodified kernel driver fail its
probe. It also reports 2170×60 but, like the T2, takes the pixels in **portrait order**:
one 60-pixel BGR column per position along the bar (`transpose=clock`). Touch input arrives as the
"Apple Inc. iBridge Touchpad" (hid-generic, `ABS_X` + `BTN_TOUCH`). Fn comes from the SPI keyboard
(`KEY_FN`). Keys are sent through a uinput virtual keyboard.

The Omarchy logo/icon in `tb/assets*` come from Omarchy (MIT). Put your own logos in `tb/assets-src/`.

## Bonus: speakers and microphone (Cirrus CS8409)

These MacBook Pros use a Cirrus Logic CS8409 audio bridge. The kernel's built-in driver
binds to it but has no Apple support, so the speakers stay silent.
[davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro) adds the Apple
support, but on kernel 7.3 it does not compile: `codec->jacktbl` changed from a `struct snd_array`
to a linked list (`jacktbl`, `jacktbl_last`, `jacktbl_used`). `audio/snd-jacktbl-list.py` ports
the three affected functions, mirroring the kernel's own `hda_jack.c`. It is applied
automatically, only on kernels that need it.

```bash
sudo audio/install.sh    # DKMS, rebuilds on kernel updates; then reboot
```

Verified on the same MacBookPro13,3 with kernel `7.3.6-17-omarchy`: speakers and microphone work.
Unlike upstream's `dkms.sh`, the DKMS source is a **real copy** in `/usr/src`, not a symlink to
your clone. A symlink into `/tmp` is a common way for this driver to break after a reboot.

## Intel GPU instead of the AMD Radeon

Out of the box, the Mac firmware hands the internal panel to the **AMD Radeon Pro**, which then
never powers down: more heat, louder fans, less battery. The **Intel HD 530** can drive the panel
instead. On current kernels Linux already sees the Intel GPU (`apple_gmux` + `vga_switcheroo`
work on this model). Only the firmware's boot choice, the `gpu-power-prefs` NVRAM variable, has
to change.

```bash
sudo scripts/macbook-gpu.sh status      # firmware preference, which GPU owns the panel
sudo scripts/macbook-gpu.sh try-intel   # Intel for the NEXT boot only, then reboot
sudo scripts/macbook-gpu.sh confirm     # it worked: keep Intel
sudo scripts/macbook-gpu.sh amd         # back to the AMD (default)
```

`try-intel` is a **trial**: early in the Intel boot, a service already sets the firmware back to
AMD. If the screen stays black, hold the power button and boot again, and you are back on AMD.
Last resort: an NVRAM reset at power-on (⌥⌘P R) also clears the variable.

`confirm` then:

- makes Hyprland draw only on the Intel GPU (`AQ_DRM_DEVICES=/dev/dri/igpu`, from
  `~/.config/uwsm/env.d/30-macbook-igpu`, which applies only while the panel is on Intel);
- powers the AMD **off** at every boot (`macbook-dgpu-off.service`, through `vga_switcheroo` and the
  gmux). It runs in the background and does not delay the login. It waits until Omarchy's boot
  splash (`omarchy-splash-hold`, which holds every GPU for a few seconds) and the greeter have
  let go of the AMD. A udev rule makes the AMD's device nodes root-only meanwhile, so browsers and
  Mesa skip it. Once it is off, the kernel refuses to let anyone open it.

Need the AMD for something heavy?

```bash
sudo scripts/macbook-gpu.sh dgpu-on     # power it up and let apps use it
DRI_PRIME=1 some-program                # run one program on the AMD
sudo scripts/macbook-gpu.sh dgpu-off    # when done (after closing it)
```

Verified on the MacBookPro13,3: `status` shows the panel on `i915`, `vga_switcheroo` reports
`DIS: Off`, and the AMD's PCI config space reads `ff ff ff ff` (no power). It is switched off about
4 s after the greeter appears, and boot userspace time stays at about 3.7 s.

Safety nets: the service never powers off an AMD that is in use. `macbook.dgpu=on` on the kernel
command line (Limine: press `e`) skips it for one boot. If an attempt ever hangs the machine, the
next boot disables the service.

**Trade-off:** on this model the USB-C/Thunderbolt display outputs are most likely wired to the
AMD, so external monitors need `sudo scripts/macbook-gpu.sh amd` and a reboot.

## Suspend (sleep)

Out of the box, a MacBookPro13,3 running this setup goes to sleep and **never wakes**:
the screen stays black and only a forced power-off helps. Two things cause it:

1. **The T1 hangs the suspend.** With the T1 attached to USB, the kernel freezes in the
   platform stage of suspend (found with `/sys/power/pm_test`; see
   [`scripts/macbook-suspend-test.sh`](scripts/macbook-suspend-test.sh)). The fix detaches the
   T1 just before sleeping, and after waking power-cycles its USB port so it enumerates again
   (it comes back unable to take a configuration, `error -71`). `tb` is stopped and started around it.
2. **Omarchy's NVMe fix misses the SSD on the 15-inch.** `omarchy-nvme-suspend-fix.service`
   writes `d3cold_allowed=0` to PCI `0000:01:00.0`, the SSD on 13-inch models, but on the
   15-inch that address is the AMD GPU; the SSD is `0000:02:00.0`. The fix finds the SSD by driver.

After waking, the SPI trackpad driver (`applespi`) is reloaded, because it can come back
reading corrupted packets (no pointer).

```bash
sudo scripts/macbook-suspend-fix.sh install   # macbook-nvme-d3cold.service + macbook-sleep.service
scripts/macbook-suspend-fix.sh status
```

**Known limitation:** after waking, the Touch Bar stays **dark until the next reboot**. The T1
is back on USB and `tb` runs, but the strip's panel has no power: it is switched on by the ACPI
method `ASOC.SOCW(1)`, which hard-freezes T1 Macs and is therefore never called (the driver's
`skip_acpi_power=1`). Until you reboot there is no ESC, F-keys or media keys, because this
keyboard has no physical top row. Hibernation does not
work either: it hangs on entry.

**Backup Escape:** `scripts/macbook-esc-key.sh install` (as your user, no sudo) makes
**Alt + the key left of 1** (`` ` `` on US layouts, `º` on Spanish) send Escape. It adds a marked
block to `~/.config/hypr/bindings.lua`; `scripts/macbook-esc-key.sh remove` takes it out.

## SSD TRIM

Omarchy encrypts the disk with LUKS2, and dm-crypt drops discard requests by default, so the
SSD is never told which blocks are free (`lsblk --discard` shows `0B` for the mapping) and
`fstrim.timer` is off. `scripts/macbook-trim.sh install` sets the persistent `allow-discards`
flag in the LUKS2 header (asks for the disk passphrase once; no kernel command-line change),
enables the weekly `fstrim.timer`, and runs a first trim.

Trade-off ([cryptsetup FAQ 5.19](https://gitlab.com/cryptsetup/cryptsetup/-/wikis/FrequentlyAskedQuestions)):
someone holding the disk can see which blocks are unused, never their contents.

## Automatic keyboard backlight

The T1 has an ambient light sensor, which Linux exposes as an HID sensor (iio device `als`,
`in_illuminance_raw`, in lux). `scripts/macbook-als.py install` runs a small service that
lights the keyboard in the dark and switches it off in bright light: full at ≤ 10 lux, off at
≥ 200 lux, on a log scale in between, smoothed. If you change the brightness yourself (or the
lock screen turns it off), it backs off for 10 minutes, or until the room light changes 3×.
When the sensor goes away (suspend, T1 reconnecting) it waits for it. Tune it with
`--max`, `--dark` and `--bright` on `install`; `journalctl -u macbook-als` shows every change.

## Left out on purpose

This repo uses only open-source code and redistributable files. Two closed Broadcom files
that some guides install are **not** used:

- **Bluetooth patch** (`BCM20703A2*.hcd`): not in `linux-firmware`; only available extracted
  from Apple or Windows drivers. Bluetooth works without it, on the chip's ROM firmware.
- **Wi-Fi `brcmfmac43602-pcie.clm_blob`**: same story; without it the driver warns that some
  channels may be unavailable. Wi-Fi works.

## Undo

- Driver: `sudo systemctl disable t1-touchbar.service`, `sudo dkms remove apple-ib-drv/0.1 --all`,
  remove `/etc/modprobe.d/apple-touchbar.conf` and `/etc/udev/rules.d/99-ibridge*.rules`.
- If the driver ever causes trouble at boot, add `modprobe.blacklist=apple_ibridge,apple_touchbar`
  to the kernel command line.
- T1 files on EFI: delete `EFI/APPLE/EMBEDDEDOS` (the T1 goes back to recovery; Linux is unaffected).
- GPU: `sudo scripts/macbook-gpu.sh amd`, then reboot.
- tb: `sudo systemctl disable --now tb && sudo systemctl enable t1-touchbar && sudo tb restore`,
  then remove `/etc/systemd/system/tb.service`, `/usr/local/lib/tb`, `/usr/local/bin/tb`.
- TRIM: `sudo scripts/macbook-trim.sh remove`.
- Keyboard light sensor: `sudo scripts/macbook-als.py remove`.
- Suspend fix: `sudo scripts/macbook-suspend-fix.sh remove`; backup Escape: `scripts/macbook-esc-key.sh remove`.
- Audio: `sudo dkms remove snd_hda_macbookpro/0.1 --all && sudo rm -rf /usr/src/snd_hda_macbookpro-0.1`, then reboot.

## Credits

This project stands on the work of many people. Thank you:

- **tigercosmos** — [T1 Touch Bar on Linux without reinstalling macOS](https://gist.github.com/tigercosmos/ecbfe1fc20b7303c1808d3ab74af1f5b):
  the protocol description (restore options, FDR, preflight pair, phase 14, FRST) the T1 restore
  follows. Its patches were not published; these are an independent implementation.
- **Armandt (AJ-dev-i60)** — [t1-touchbar](https://github.com/AJ-dev-i60/t1-touchbar) (MIT), the
  kernel-7 Touch Bar driver. It builds on `apple-ib-drv` by **Ronald Tschalär** and
  **roadrunner2**.
- **Kerem Karabay** — the kernel's `appletbdrm` (T2 Touch Bar display, GPL-2.0), whose protocol
  `tb` speaks.
- **Phennova** — [apple-touchbar-driver](https://github.com/Phennova/apple-touchbar-driver) (GPL-2.0),
  for the idea of using the T1's USB configuration 2 as a raw display.
- **davidjo** — [snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro) (GPL-2.0), the
  Apple CS8409 audio driver.
- **Bruno Bierbaumer, Andreas Heider, Malte Bargholz** — [gpu-switch](https://github.com/0xbb/gpu-switch)
  (MIT), for the `gpu-power-prefs` variable format.
- **Dunedan and contributors** — [mbp-2016-linux](https://github.com/Dunedan/mbp-2016-linux), years of
  hardware notes on these machines.
- [nohzafk/omarchy-macbookpro-t1](https://github.com/nohzafk/omarchy-macbookpro-t1) and
  [mythopoeic/macbookpro14-3-linux](https://github.com/mythopoeic/macbookpro14-3-linux), for the
  T1 diagnosis and the external-macOS route.
- **The libimobiledevice team** (Nikias Bassen, Martin Szulecki and contributors) —
  [libimobiledevice](https://github.com/libimobiledevice), the base of the T1 restore.
- [hfsfuse](https://github.com/0x09/hfsfuse) (used to read the restore ramdisk), [libusb](https://libusb.info),
  [FFmpeg](https://ffmpeg.org), [ImageMagick](https://imagemagick.org), [librsvg](https://gitlab.gnome.org/GNOME/librsvg),
  [DKMS](https://github.com/dell/dkms), and [JetBrains Mono](https://www.jetbrains.com/lp/mono/) /
  [Nerd Fonts](https://www.nerdfonts.com) (OFL-1.1).
- **[Omarchy](https://github.com/omacom/omarchy)** (MIT) — DHH, the Omacom Foundation and
  contributors. The Omarchy logo and icon in `tb/assets*` come from it.

## License

Each part keeps the license of the code it derives from:

| Path | License | Why |
|---|---|---|
| `patches/*` | license of the patched project: `libirecovery` LGPL-2.1+, `usbmuxd` GPL-2.0/3.0, `idevicerestore` LGPL-3.0 | derivative works |
| `tb/`, `tools/tb-display-*`, `tools/usbdesc.py` | GPL-2.0-only ([text](LICENSES/GPL-2.0-only.txt)) | `tb` implements the protocol of the kernel's GPL-2.0 `appletbdrm` |
| `audio/` | GPL-2.0-only ([text](LICENSES/GPL-2.0-only.txt)) | ports code from davidjo's driver and the kernel (GPL-2.0) |
| everything else (scripts, other tools) | GPL-3.0-or-later ([text](LICENSE)) | original work |
| `tb/assets*` Omarchy logo/icon | MIT (Omarchy) | used with attribution |

Files carry `SPDX-License-Identifier` headers.

**Not open source, and not in this repository:** Apple's T1 firmware (`EmbeddedOSFirmware.pkg`).
The T1 only runs Apple-signed firmware, so it cannot be replaced. Each user downloads it directly
from Apple's servers, for their own Mac, and the setup checks its SHA-256. Nothing from Apple is
redistributed here. The Wi-Fi/Bluetooth firmware comes from your distribution (`linux-firmware`).

No warranty: this flashes firmware on a coprocessor. Apple, MacBook Pro and Touch Bar are
trademarks of Apple Inc.; Omarchy is a project of the Omacom Foundation. This project is not
affiliated with either.
