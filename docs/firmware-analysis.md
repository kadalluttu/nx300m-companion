# Samsung NX300M Firmware Analysis

Verified findings from reverse-engineering the NX300M's firmware images
(stock 1.10, stock 1.15, community MFW 1.15). All data below was extracted and
confirmed from the actual images, not copied from third-party docs.

## Hardware

| Component | Detail |
|---|---|
| SoC | Samsung DRIMeIV — ARMv7 (Cortex-A9 class) + NEON, **softfp EABI5** (ELF flags `0x5000002`) |
| RAM | 512 MB |
| Storage | NAND flash (UBIFS rootfs) + SD (`/mnt/mmc`, exFAT) |
| Kernel | Linux 3.5.0 |
| Userspace | Tizen 1.0 ("SLP" = Samsung Linux Platform), glibc 2.13 |
| GUI | X.org + EFL/Edje (Enlightenment 1.2), elementary 1.0.99, theme `tizen-hd` |
| Boot chain | D4_IPL (8KB) → D4_PNLBL (64KB, UART shell) → uImage kernel → platform.img rootfs |

## SLP firmware container format (V1)

Used by NX300/NX300M/NX2000/NX30/Galaxy NX. Implemented in
[`tools/slp_parse.py`](../tools/slp_parse.py).

### 64-byte meta header `<4s8s16s16sbI15s`

| Offset | Size | Name | Example |
|---|---|---|---|
| 0 | 4 | magic | `"SLP\0"` |
| 4 | 8 | version_user | `"1.15"` |
| 12 | 16 | project_name | `"NX300M"` |
| 28 | 16 | version_date | `"NX300MGLUANL1"` (1.15) / `"NX300MGLUANB5"` (1.10) |
| 44 | 1 | has_pcache | 0/1 |
| 45 | 4 | pcache_offset | offset of pcache.list image header |
| 49 | 15 | reserved | zero |

### Per-partition image headers — 5 × 16 bytes `<IIII>`

| Field | Meaning |
|---|---|
| `img_len` | partition size in bytes |
| `crc32` | **JAMCRC** = `(~zlib.crc32(data)) & 0xffffffff` — *not* plain zlib CRC! |
| `img_offset` | absolute offset of the partition data |
| `magic` | derived from `0x87654321`, nibble-shifted per position (see below) |

Verified magic sequence:

```
vImage      0xffffffff      D4_PNLBL   0x65ffffff
D4_IPL      0x7fffffff      uImage     0x543fffff
                            platform   0x4321ffff
                            pcache     0x32100fff
```

### Partition table (stock 1.15, byte-verified)

| # | Partition | Size | Notes |
|---|---|---|---|
| 0 | `vImage` | 5,193,616 | updater Linux (u-boot uImage, boots for firmware updates) |
| 1 | `D4_IPL.bin` | 7,652 | initial program loader |
| 2 | `D4_PNLBL.bin` | 63,580 | NAND bootloader (second stage) |
| 3 | `uImage` | 2,745,848 | boot kernel, Linux 3.5.0, load addr 0xC0008000 |
| 4 | `platform.img` | 323,092,480 | **UBI image v1** — the rootfs (see below) |
| 5 | `pcache.list` | 36,864 | mostly `0xff` (erased NAND pages) |

**Key finding:** `vImage`, `D4_IPL` and `D4_PNLBL` are byte-identical between
stock 1.10 and 1.15 — Samsung only ever shipped kernel + rootfs updates.

## UBI rootfs geometry

- PEB 128 KB, LEB 124 KB (126,976), min I/O 2048
- single dynamic volume `rootdir` (autoresize), ~2,465 PEBs
- extract with `ubireader_extract_files` (pip `ubi_reader`); note: `-k`
  (preserve perms) fails as non-root — run without it

## The autoexec.sh story (why the MFW exists)

`libmisc.so` exports `start_script()` / `stop_script()` / `script_name`
(`"/mnt/mmc/autoexec.sh"`). A boot daemon calls `start_script()`, which
executes the SD card's `autoexec.sh` as root.

In firmware **1.10**, `start_script` is a real 552-byte implementation.
In **1.11–1.15** Samsung replaced it with an **8-byte stub**:

```asm
mov r0, #0    ; return NULL
bx lr
```

(via `readelf` + capstone disassembly of both `usr/lib/libmisc.so` versions).

## Community MFW (modified firmware) — forensic diff

File-level diff of the [NX300M-MFW](https://github.com/fritzchentastig/NX300M-MFW)
rootfs vs stock 1.15 (13,709 files compared by SHA-256):

```
+ usr/sbin/telnetd   (copy of busybox)
+ usr/sbin/ftpd      (copy of busybox)
+ usr/sbin/chroot    (copy of busybox)
~ usr/lib/libmisc.so   7,340 → 8,140 B  (= 1.10's, sha256 188d1c69…)
~ bin/busybox       896,264 → 916,748 B (= 1.10's, sha256 5b9dba4b…)
```

Everything else — kernel, bootloaders, 13.7k files — byte-identical.
Header identity stays `1.15`, so the camera still reports 1.15 after flashing.

**Why swap busybox?** Stock 1.15's busybox (built 2014-05-15) has the
`telnetd`/`ftpd` applets **compiled out**; 1.10's busybox (2013-06-04)
includes them. Restoring the `/usr/sbin` symlinks alone is not enough.

## Camera GUI architecture

- Main app: `di-camera-app-nx300` (3.2 MB) — started by
  `/usr/lib/X11/xinit/xinitrc` as the X session
- 33 Edje themes: `/usr/share/edje/di-camera-app-nx300/*.edj`
  (liveview, menu, popup, modedial, iFunction, playback, hdmi_*, …) —
  loaded by **absolute path**
- Menu logic + item tables (`MENU_*`) live inside the app binary
- `usr/bin/st` — vendor key/touch injection tool; Samsung's own test scripts
  in `/usr/scripts/` use it (`capture.sh` = infinite shoot loop)
- `vconftool` — scriptable Tizen settings (vconf `memory/*` keys)
- Hidden dev menu: `nx_dev.adj` on SD + button sequence (movie limit removal,
  no-lens release, AF-fail release)
