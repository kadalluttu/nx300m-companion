# Flashing the NX300M

> ⚠️ **Risk disclaimer** — flashing custom firmware can permanently damage
> your camera, void your warranty, and destroy data. **By flashing, you
> accept all risks** described in [DISCLAIMER.md](DISCLAIMER.md). Back up
> your SD card first, charge the battery fully, and read the recovery
> options below before you start.

How to flash stock or modified firmware. Everything runs from the camera's
own menu — no cables needed.

## Pre-flight

1. **Check current firmware**: Menu → Settings (gear) → Device Information
   → Body version (any of 1.10–1.15 is fine)
2. **Charge the battery fully** (or AC via USB) — power loss mid-write is
   the main brick risk
3. **SD card formatted as exFAT** (stock firmware requirement)

## Firmware sources

| Image | Source |
|---|---|
| **MFW 1.15** (recommended — enables `autoexec.sh`) | [nxfiles mirror](https://nxfiles.nx.tc/files/NX300M/Firmware-Modified/nx300m.bin) · [GitHub releases](https://github.com/fritzchentastig/NX300M-MFW/releases) |
| Stock 1.15 (ZIP — extract `nx300m.bin`) | [nxfiles mirror](https://nxfiles.nx.tc/files/NX300M/Firmware/NX300M_FW_v1.15.zip) |
| Stock 1.10 (last with native autoexec) | [nxfiles mirror](https://nxfiles.nx.tc/files/NX300M/Firmware/NX300M_FW_v1.10.zip) |
| Samsung OSS source release (609 MB) | [nxfiles mirror](https://nxfiles.nx.tc/files/NX300M/Source/nx300m_2014-06-27.tar.gz) |

MFW 1.15 SHA-256:
`f5448bea9bcb3b3a8d7b47276602f2e5e2ca4213ab4cde39d8b3dfccccec8ce8`

## Procedure

1. Copy `nx300m.bin` (exactly that name) to the SD card root — the SD-card
   package from this repo can live on the same card, they don't conflict
2. Insert card, power on
3. **Menu → Settings → Device Information → Firmware Update → Body Firmware
   Update** → confirm
4. The camera reboots into the updater system (the `vImage` partition boots a
   small Linux with a progress GUI), validates the header + per-partition
   JAMCRCs, writes kernel + rootfs to NAND, reboots (~a few minutes —
   **never power off during this**)
5. Verify: Device Information still shows **1.15** (MFW keeps the stock
   identity by design)

## What the MFW changes

Stock 1.15 rootfs + `libmisc.so` from 1.10 (restores `autoexec.sh`
execution) + busybox from 1.10 (restores `telnetd`/`ftpd` applets) + three
`/usr/sbin` symlinks. Full forensic diff: [firmware-analysis.md](firmware-analysis.md).

## If something goes wrong

- **Bad rootfs** (worst realistic case): bootloader + updater partitions
  survive most mistakes — put a known-good `nx300m.bin` on the card and
  re-flash
- **Full brick recovery — dnloader mode**: disassemble the case (careful:
  ribbon cable to the display), short the two triangular contact pads on the
  mainboard while powering on, release; the LED blinks and the camera flashes
  from a **FAT32** SD card **< 1 GB** (dnloader can only read FAT32).
  Documented in the [samsung-nx-hacks wiki](https://github.com/ge0rg/samsung-nx-hacks/wiki/NX300-Bootloader)

## After flashing

Boot with the SD package in → `autoexec.sh` runs:
- telnet root shell (:23) + FTP (:21) once WiFi is up
- `lutwatch.sh` auto-grades new photos with the active LUT
- the demo EFL app shows on screen ~12 s after boot
- everything logs to `/mnt/mmc/autoexec.log`
