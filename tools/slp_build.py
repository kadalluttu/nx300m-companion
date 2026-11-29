#!/usr/bin/env python3
"""
slp_build.py — assemble a Samsung SLP (V1) firmware image for NX300M.

Container layout (verified against stock 1.10/1.15 and MFW 1.15):
  - 64-byte meta header
  - 5 x 16-byte partition image headers (fixed order, fixed magics)
  - partition data: vImage, D4_IPL, D4_PNLBL, uImage, platform.img
  - 16-byte pcache.list image header (at pcache_offset)
  - pcache.list data

CRC is JAMCRC = (~zlib.crc32(data)) & 0xffffffff.

Usage:
    python3 slp_build.py --platform PLATFORM.img [--vimage F] [--ipl F]
        [--pnlbl F] [--uimage F] [--pcache F] [--out OUT.bin]
        [--version 1.15] [--project NX300M] [--vdate NX300MGLUANL1]
    (partition files default to the stock 1.15 extractions)
"""
import argparse
import binascii
import os
import struct

PARTS = [
    # (name, key, magic, default_path relative to firmware dir)
    ("vImage", "vimage", 0xFFFFFFFF, "v1.15-extracted/vImage"),
    ("D4_IPL.bin", "ipl", 0x7FFFFFFF, "v1.15-extracted/D4_IPL.bin"),
    ("D4_PNLBL.bin", "pnlbl", 0x65FFFFFF, "v1.15-extracted/D4_PNLBL.bin"),
    ("uImage", "uimage", 0x543FFFFF, "v1.15-extracted/uImage"),
    ("platform.img", "platform", 0x4321FFFF, None),
]
PCACHE_MAGIC = 0x32100FFF
FW_IMAGES = [p[0] for p in PARTS]


def jamcrc(data):
    return (~binascii.crc32(data)) & 0xFFFFFFFF


def main():
    ap = argparse.ArgumentParser(description="SLP V1 firmware assembler")
    ap.add_argument("--platform", required=True, help="platform.img (UBI rootfs)")
    for _, key, _, default in PARTS[:-1]:
        ap.add_argument(f"--{key}", default=os.path.join(
            os.path.expanduser("~/nx300m-firmware"), default),
            help=f"{key} partition file")
    ap.add_argument("--pcache", default=os.path.expanduser(
        "~/nx300m-firmware/v1.15-extracted/pcache.list"))
    ap.add_argument("--out", required=True)
    ap.add_argument("--version", default="1.15")
    ap.add_argument("--project", default="NX300M")
    ap.add_argument("--vdate", default="NX300MGLUANL1")
    args = ap.parse_args()

    meta = b"SLP\x00"
    vuser = args.version.encode()[:7].ljust(8, b"\x00")
    project = args.project.encode()[:15].ljust(16, b"\x00")
    vdate = args.vdate.encode()[:15].ljust(16, b"\x00")

    # read all partitions
    blobs = []
    for name, key, magic, _ in PARTS:
        path = args.platform if name == "platform.img" else getattr(args, key)
        with open(path, "rb") as f:
            blobs.append((name, f.read(), magic, path))
    with open(args.pcache, "rb") as f:
        pcache = f.read()

    # compute layout: 64 meta + 5*16 headers, then data; pcache header after
    pcache_offset = 64 + 5 * 16 + sum(len(b) for _, b, _, _ in blobs)

    # sanity: pcache_offset must fit in uint32
    total = pcache_offset + 16 + len(pcache)

    with open(args.out, "wb") as out:
        # meta header: magic, version_user, project, version_date,
        # has_pcache=1, pcache_offset, reserved
        out.write(struct.pack("<4s8s16s16sbI15s", meta, vuser, project, vdate,
                              1, pcache_offset, b"\x00" * 15))
        # partition headers
        off = 64 + 5 * 16
        for name, data, magic, path in blobs:
            out.write(struct.pack("<IIII", len(data), jamcrc(data), off, magic))
            off += len(data)
        # pcache header goes AFTER the 5 partition headers — but is WRITTEN
        # after the partition data, at pcache_offset (end of platform data)
        # write order: meta, 5 headers, 5 data blobs, pcache header, pcache data
        for _, data, _, _ in blobs:
            out.write(data)
        out.write(struct.pack("<IIII", len(pcache), jamcrc(pcache),
                               pcache_offset + 16, PCACHE_MAGIC))
        out.write(pcache)

    print(f"built {args.out} ({total} bytes)")
    for name, data, magic, path in blobs:
        print(f"  {name:<14} len={len(data):>9} crc={jamcrc(data):08x} "
              f"magic={magic:08x} <- {path}")
    print(f"  pcache.list   len={len(pcache):>9} crc={jamcrc(pcache):08x} "
          f"@ header 0x{pcache_offset:x}")


if __name__ == "__main__":
    main()
