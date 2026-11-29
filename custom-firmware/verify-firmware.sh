#!/bin/bash
# ============================================================================
# verify-firmware.sh — deep verification of the custom firmware build
# (runs AFTER ./build-firmware.sh; every check must pass before flashing)
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

FW=nx300m-companion-1.15.bin
STOCK_CRCS="vImage:2b188808 D4_IPL.bin:73a3dc5c D4_PNLBL.bin:27cfe4fc uImage:aa0df737"
QEMU=$HOME/qemu-test/qemu-extract/usr/bin/qemu-arm-static
F=$HOME/xtool/extract/usr/bin/fakeroot-sysv

echo "=== [1] SLP container: all CRCs + identity ==="
/usr/bin/python3 $HOME/nx300m-repo/tools/slp_parse.py $FW

echo
echo "=== [2] unchanged partitions must match STOCK 1.15 CRCs ==="
/usr/bin/python3 - << 'EOF'
import struct, binascii, sys
fw = open("nx300m-companion-1.15.bin", "rb").read()
meta = struct.unpack("<4s8s16s16sbI15s", fw[:64])
print(f"identity: {meta[2].rstrip(bytes(1)).decode()} {meta[1].rstrip(bytes(1)).decode()} ({meta[3].rstrip(bytes(1)).decode()})")
expected = {"vImage": 0x2b188808, "D4_IPL.bin": 0x73a3dc5c, "D4_PNLBL.bin": 0x27cfe4fc, "uImage": 0xaa0df737}
ok = True
off = 64
for name in ["vImage", "D4_IPL.bin", "D4_PNLBL.bin", "uImage", "platform.img"]:
    ln, crc, ioff, mg = struct.unpack("<IIII", fw[off:off+16]); off += 16
    actual = (~binascii.crc32(fw[ioff:ioff+ln])) & 0xffffffff
    status = "OK"
    if name in expected and crc != expected[name]:
        status = "FAIL (differs from stock!)"; ok = False
    if actual != crc:
        status = "FAIL (CRC mismatch)"; ok = False
    print(f"  {name:<14} crc={crc:08x} {status}")
sys.exit(0 if ok else 1)
EOF

echo
echo "=== [3] new platform.img: UBIFS superblock (compression, geometry) ==="
/usr/bin/python3 - << 'EOF'
import struct, sys
fw = open("nx300m-companion-1.15.bin", "rb").read()
off = 64
for name in ["vImage", "D4_IPL.bin", "D4_PNLBL.bin", "uImage", "platform.img"]:
    ln, crc, ioff, mg = struct.unpack("<IIII", fw[off:off+16]); off += 16
    if name == "platform.img":
        open("/tmp/verify-platform.img", "wb").write(fw[ioff:ioff+ln])
data = open("/tmp/verify-platform.img", "rb").read()
sb = data[2*131072 + 4096: 2*131072 + 4096 + 120]
min_io, leb_size, leb_cnt, max_leb_cnt = struct.unpack("<IIII", sb[32:48])
compr = struct.unpack("<H", sb[84:86])[0]
compr_name = {0: "none", 1: "lzo", 2: "zlib"}.get(compr, compr)
print(f"  min_io={min_io} leb_size={leb_size} leb_cnt={leb_cnt} max_leb_cnt={max_leb_cnt} compr={compr_name}")
pebs = (len(data) + 131071) // 131072
print(f"  image = {len(data)} bytes = {pebs} PEBs (stock=2466, MFW=2482, partition=2891)")
ok = min_io == 2048 and leb_size == 126976 and compr == 1 and pebs < 2891
print("  OK" if ok else "  FAIL (geometry/compression/size)")
sys.exit(0 if ok else 1)
EOF

echo
echo "=== [4] rootfs content: re-extract and check our tools survived ==="
rm -rf verify-out
$F -s verify-state.db -- /home/lenovoai/.local/bin/ubireader_extract_files -k -o verify-out /tmp/verify-platform.img 2>/dev/null
R=$(find verify-out -type d -name rootdir)
FILES=$(find $R -type f | wc -l)
echo "  files: $FILES (expected 13723)"
$F -i verify-state.db -s verify-state.db -- stat -c "  %A %U:%G %s %n" $R/usr/bin/nxlut $R/usr/bin/nxhello $R/bin/busybox
LUTS=$(ls $R/usr/share/nx300m-companion/luts/*.cube | wc -l)
echo "  LUTs baked: $LUTS (expected 8)"
cat $R/usr/share/nx300m-companion/VERSION

echo
echo "=== [5] qemu smoke test: baked nxlut runs against the new rootfs ==="
chmod +x $R/usr/bin/nxlut $R/bin/busybox 2>/dev/null || true
env -u LD_LIBRARY_PATH LC_ALL=C $QEMU -L $R $R/usr/bin/nxlut 2>&1 | head -3

echo
echo "ALL CHECKS DONE — review output above before flashing."
