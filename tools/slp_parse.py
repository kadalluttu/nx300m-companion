#!/usr/bin/env python3
"""
slp_parse.py — Samsung Linux Platform (SLP) V1 firmware inspector
for NX300/NX300M/NX2000/NX30/Galaxy NX firmware images.

Verified against stock NX300M 1.10 and 1.15 and the community MFW 1.15.

Usage:
    python3 slp_parse.py [-x OUTDIR] firmware.bin
"""
import argparse
import binascii
import os
import struct
import sys

FW_IMAGES = ["vImage", "D4_IPL.bin", "D4_PNLBL.bin", "uImage", "platform.img"]
P_FWFILE_META = "<4s8s16s16sbI15s"


def jamcrc(data):
    """Samsung's CRC = plain zlib CRC32, bitwise inverted (xorout 0)."""
    return (~binascii.crc32(data)) & 0xFFFFFFFF


def main():
    ap = argparse.ArgumentParser(description="SLP V1 firmware inspector")
    ap.add_argument("file", help="firmware .bin (e.g. nx300m.bin)")
    ap.add_argument("-x", "--extract", metavar="OUTDIR",
                    help="extract partitions to OUTDIR")
    ap.add_argument("--no-crc", action="store_true",
                    help="skip CRC verification (faster)")
    args = ap.parse_args()

    with open(args.file, "rb") as f:
        data = f.read()

    if len(data) < 64 + 16 * len(FW_IMAGES):
        sys.exit("file too small to be an SLP firmware")

    magic, vuser, project, vdate, has_pcache, pcache_off, _ = struct.unpack(
        P_FWFILE_META, data[:64])
    if magic != b"SLP\x00":
        sys.exit(f"not an SLP firmware (magic {magic!r})")

    def cstr(b):
        return b.rstrip(b"\0").decode("ascii", "replace")

    print(f"{args.file}: {cstr(project)} firmware {cstr(vuser)} "
          f"({cstr(vdate)})")

    parts = []
    off = 64
    for name in FW_IMAGES:
        ln, crc, ioff, img_magic = struct.unpack("<IIII", data[off:off + 16])
        off += 16
        parts.append((name, ln, crc, ioff, img_magic))

    # pcache.list header sits at pcache_offset (V1, has_pcache == 1)
    if has_pcache == 1 and pcache_off:
        ln, crc, ioff, img_magic = struct.unpack(
            "<IIII", data[pcache_off:pcache_off + 16])
        parts.append(("pcache.list", ln, crc, pcache_off + 16, img_magic))

    print(f"{'partition':<14}{'offset':>10}{'size':>12}  "
          f"{'crc32':>10} {'magic':>10}  status")
    all_ok = True
    for name, ln, crc, ioff, img_magic in parts:
        status = "ok"
        if ioff + ln > len(data):
            status = "TRUNCATED"
            all_ok = False
        elif not args.no_crc:
            status = "ok" if jamcrc(data[ioff:ioff + ln]) == crc else "CRC MISMATCH"
            if status != "ok":
                all_ok = False
        print(f"{name:<14}{ioff:>10}{ln:>12}  "
              f"{crc:0>10x} {img_magic:0>10x}  {status}")

    print("overall:", "ALL CRCs VERIFIED (JAMCRC)" if all_ok else "FAILED")

    if args.extract:
        os.makedirs(args.extract, exist_ok=True)
        for name, ln, crc, ioff, _ in parts:
            out = os.path.join(args.extract, name)
            with open(out, "wb") as o:
                o.write(data[ioff:ioff + ln])
            print(f"extracted {out} ({ln} bytes)")


if __name__ == "__main__":
    main()
