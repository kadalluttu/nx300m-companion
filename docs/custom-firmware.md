# Building a custom firmware image

This repo can produce its own flashable firmware: the MFW rootfs + our tools
baked in, assembled into a stock-compatible SLP container.

## What goes in

- Base: MFW 1.15 rootfs (13,712 files — restores `autoexec.sh` execution and
  `telnetd`/`ftpd`)
- Added: `/usr/bin/nxlut`, `/usr/bin/nxhello`,
  `/usr/share/nx300m-companion/` (8 film `.cube` LUTs + VERSION marker)
- Unchanged (byte-identical to stock 1.15): `vImage`, `D4_IPL`,
  `D4_PNLBL`, `uImage`, `pcache.list` — only `platform.img` is rebuilt
- Identity stays `1.15` so the updater accepts it and the camera reports 1.15

## Verified build parameters (from stock + MFW UBIFS superblocks)

| Parameter | Value |
|---|---|
| min I/O unit | 2048 |
| LEB size | 126,976 |
| PEB size | 131,072 |
| compression | LZO (`-x lzo`) |
| max LEB count | 2600 (stock used 4096, MFW 3200 — both proven) |
| volume | `rootdir`, dynamic, autoresize (partition = 2891 PEBs) |
| CRC | JAMCRC (bitwise-inverted zlib CRC32) |
| container | SLP V1 — proven by byte-identical stock rebuild with `slp_build.py` |

## Process

1. Stage the rootfs: extract the MFW `platform.img` with
   `ubireader_extract_files -k` **under fakeroot** (preserves modes/ownership;
   the image contains no device nodes — verified — so nothing is lost),
   then add our tools with correct modes (`755`, `root:root`)
2. Build the UBIFS image from the staged rootfs with the geometry above
   (min I/O 2048, LEB 126976, max LEB count 2600, LZO) — still inside the
   same fakeroot session so modes/ownership are baked in
3. `ubinize -p 131072 -m 2048 -O 2048` with the `rootdir` autoresize volume
4. `tools/slp_build.py --platform platform-custom.img` assembles the final
   `.bin` (stock partitions + our rootfs)
5. Verify with `tools/slp_parse.py` (all CRCs), compare unchanged partitions'
   CRCs against stock, and re-extract the new `platform.img` to confirm
   content and file modes survived

`slp_build.py` is proven correct: rebuilding stock 1.15 from its own
partitions yields a **byte-identical** image.

## Flashing

Same as any firmware: rename to `nx300m.bin`, exFAT SD root, Menu → Settings →
Device Information → Firmware Update → Body Firmware Update. See
[flashing.md](flashing.md). Recovery paths (vImage + dnloader) unchanged.

## Build 1.0 — verified reference build (2026-11-29)

| Property | Value |
|---|---|
| File | `nx300m-companion-1.15.bin` (see the [firmware release](https://github.com/kadalluttu/nx300m-companion/releases/tag/firmware)) |
| Size | 337,431,656 bytes = 2513 PEBs |
| SHA-256 | `0974c1b06efef18f5e1ba88e36ce8bc16a0559cc61ed865f636a49074e04937e` |
| Rootfs | 13,723 files (MFW 13,712 + nxlut + nxhello + 8 LUTs + VERSION) |
| Checks | all 5 green: container CRCs · stock-partition byte-match · superblock (LZO, 2513 < 2891 PEBs) · rootfs roundtrip (tools + modes) · baked-nxlut qemu smoke test |

The exact scripts: [`custom-firmware/`](../custom-firmware/).
