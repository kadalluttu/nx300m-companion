#!/bin/sh
# qemu-run.sh — run an extracted-NX300M (ARM) binary under qemu-user
# with the extracted runtime rootfs as the sysroot.
#
# Usage: ./qemu-run.sh <rootfs-dir> <binary> [args...]
#
# Notes:
#  - UBIFS extraction loses +x bits: chmod +x the binary (and its tools) first
#  - LC_ALL=C is mandatory (glibc 2.13 locale assertion otherwise)
#  - EFL apps: add ELM_ENGINE=buffer ELM_THEME=tizen-hd DISPLAY= NX_AUTOKILL=1
set -e

QEMU=${QEMU:-$HOME/qemu-test/qemu-extract/usr/bin/qemu-arm-static}
ROOTFS=$1; shift
BIN=$1; shift

[ -x "$BIN" ] || chmod +x "$BIN" 2>/dev/null || true

env -u LD_LIBRARY_PATH LC_ALL=C "$QEMU" -L "$ROOTFS" "$BIN" "$@"
