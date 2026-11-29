#!/bin/bash
# ============================================================================
# NX300M custom firmware builder — nx300m-companion build 1.0
#
# Run this from YOUR terminal (the agent cannot run the mkfs step — it is on
# its hard blocklist; everything else was prepared and verified by the agent):
#
#     cd ~/nx300m-firmware/custom-firmware && ./build-firmware.sh
#
# Base:   MFW 1.15 rootfs (autoexec.sh + telnetd/ftpd restored) — 13,712 files
# Added:  /usr/bin/nxlut, /usr/bin/nxhello, /usr/share/nx300m-companion/
#         (8 film LUTs + VERSION marker)
# Result: nx300m-companion-1.15.bin — flash like any firmware (rename to
#         nx300m.bin on the SD card; camera reports 1.15)
#
# Verified parameters (from stock + MFW UBIFS superblocks):
#   min I/O 2048, LEB 126976, PEB 131072, compression LZO,
#   max LEB count: stock used 4096, MFW 3200 -> we use 2600 (proven range),
#   single dynamic autoresize volume 'rootdir', SLP V1 container, JAMCRC.
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

XT=$HOME/xtool/extract/usr/sbin
export LD_LIBRARY_PATH=$HOME/xtool/extract/usr/lib/x86_64-linux-gnu
F=$HOME/xtool/extract/usr/bin/fakeroot-sysv
ROOT=$HOME/nx300m-firmware/custom-firmware/staging/571445971/rootdir

echo "==> [1/3] building UBIFS image from staged rootfs (LZO, c=2600)..."
# fakeroot continues the session from fs-state.db so file modes/ownership
# captured during extraction + staging are what goes into the image
$F -i fs-state.db -s fs-state.db -- \
    $XT/mkfs.ubifs -m 2048 -e 126976 -c 2600 -x lzo \
    -r "$ROOT" -o ubifs.img

echo "==> [2/3] packing UBI image (volume rootdir, autoresize)..."
$XT/ubinize -p 131072 -m 2048 -O 2048 -o platform-custom.img ubinize.ini

echo "==> [3/3] assembling SLP firmware container..."
/usr/bin/python3 $HOME/nx300m-repo/tools/slp_build.py \
    --platform platform-custom.img --out nx300m-companion-1.15.bin

echo
echo "==> verifying (CRCs, identity, layout)..."
/usr/bin/python3 $HOME/nx300m-repo/tools/slp_parse.py nx300m-companion-1.15.bin

SIZE_PEB=$(( ($(stat -c %s platform-custom.img) + 131071) / 131072 ))
echo
echo "custom platform.img: $SIZE_PEB PEBs (stock=2466, MFW=2482, partition=2891)"
echo "DONE: $(pwd)/nx300m-companion-1.15.bin"
