#!/bin/bash
# Cross-build a companion EFL app for the NX300M against the imagedev sysroot
set -e
export LD_LIBRARY_PATH=$HOME/xtool/sysroot-x86/usr/lib/x86_64-linux-gnu
XT=$HOME/xtool/sysroot-x86/usr/bin/arm-linux-gnueabi-gcc
SYS=$HOME/nx300m-firmware/imagedev
OUT=${2:-hello}

# gcc internal headers (stddef.h etc.) - not found automatically under --sysroot
INC="-I$HOME/xtool/sysroot-x86/usr/lib/gcc-cross/arm-linux-gnueabi/13/include \
-I$SYS/usr/include/elementary-1 \
-I$SYS/usr/include/eina-1 -I$SYS/usr/include/eina-1/eina \
-I$SYS/usr/include/eet-1 -I$SYS/usr/include/evas-1 \
-I$SYS/usr/include/pixman-1 -I$SYS/usr/include/freetype2 \
-I$SYS/usr/include/harfbuzz -I$SYS/usr/include/ecore-1 \
-I$SYS/usr/include/glib-2.0 -I$SYS/usr/lib/glib-2.0/include \
-I$SYS/usr/include/edje-1 -I$SYS/usr/include/embryo-1 \
-I$SYS/usr/include/efreet-1 -I$SYS/usr/include/e_dbus-1 \
-I$SYS/usr/include/dbus-1.0 -I$SYS/usr/lib/dbus-1.0/include \
-I$SYS/usr/include/ethumb-1"

# libs per Samsung's elementary.pc Libs line
LIBS="-lelementary -lm -leet -levas -lrt -lecore -leina -lecore_evas -lecore_file -ledje \
-lefreet -lefreet_mime -lefreet_trash -ledbus -ldbus-1 -lpthread -lethumb_client -lecore_imf -lecore_con"

$XT --sysroot=$SYS \
    -marm -march=armv7-a -mfloat-abi=softfp -mfpu=neon \
    -O2 -Wall -o "$OUT" "$1" $INC $LIBS
echo "built: $OUT"
