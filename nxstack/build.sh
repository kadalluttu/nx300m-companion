#!/bin/bash
# Cross-build nxstack for the NX300M against the imagedev sysroot
# (camera's own libjpeg; softfp ARMv7 + NEON — same target as nxlut)
set -e
export LD_LIBRARY_PATH=$HOME/xtool/sysroot-x86/usr/lib/x86_64-linux-gnu
XT=$HOME/xtool/sysroot-x86/usr/bin/arm-linux-gnueabi-gcc
SYS=$HOME/nx300m-firmware/imagedev

$XT --sysroot=$SYS \
    -marm -march=armv7-a -mfloat-abi=softfp -mfpu=neon \
    -O2 -Wall -o "$2" "$1" -ljpeg -lm
echo "built: $2"
