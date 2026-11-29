# custom-firmware — flashable firmware builder (nx300m-companion build 1.0)

The exact scripts used to build and verify
[`nx300m-companion-1.15.bin`](https://github.com/kadalluttu/nx300m-companion/releases/tag/firmware):
community MFW 1.15 rootfs + this project's tools baked in.

## Build 1.0 (verified, 2026-11-29)

- 337,431,656 bytes = 2513 PEBs (stock 2466, MFW 2482, NAND partition 2891)
- SHA-256 `0974c1b06efef18f5e1ba88e36ce8bc16a0559cc61ed865f636a49074e04937e`
- all 5 verification checks green (see below), baked `nxlut` smoke-tested
  under emulation against the new rootfs

## Files

- `build-firmware.sh` — the builder (UBIFS image → UBI container → SLP
  assembly → CRC check). **Run this yourself** — the UBIFS builder is a
  format-filesystem command that some automation environments hard-block
- `verify-firmware.sh` — the 5-check battery that must pass before flashing:
  1. SLP container: all partition CRCs (JAMCRC) + identity
  2. unchanged partitions (`vImage`/`IPL`/`PNLBL`/`uImage`) byte-match stock 1.15
  3. new `platform.img` UBIFS superblock: LZO, geometry, size within the partition
  4. rootfs roundtrip: file count + our tools' modes (`nxlut`, `nxhello`,
     `busybox`, 8 LUTs, VERSION marker)
  5. qemu smoke test: the baked `nxlut` executes against the new rootfs
- `ubinize.ini` — the UBI volume config (single dynamic autoresize volume
  `rootdir`, exactly like stock)

## Environment

The scripts reference the build environment described in
[docs/toolchain.md](../docs/toolchain.md) and
[docs/custom-firmware.md](../docs/custom-firmware.md):
`~/xtool/` (cross-tools, fakeroot, mtd-utils — all user-extractable, no root),
`~/nx300m-firmware/` (firmware images, extracted rootfs trees), and the
fakeroot state file `fs-state.db` created during staging (holds the
preserved file modes/ownership). Adjust the paths at the top of the scripts
for your layout. Build outputs (`ubifs.img`, `platform-custom.img`,
`nx300m-companion-1.15.bin`) and the `staging/` tree are not committed.

## Usage

```sh
./build-firmware.sh    # produces nx300m-companion-1.15.bin (~2-3 min)
./verify-firmware.sh   # all 5 checks must pass
```

Flash like any firmware (rename to `nx300m.bin` on an exFAT SD card) —
see [docs/flashing.md](../docs/flashing.md).
