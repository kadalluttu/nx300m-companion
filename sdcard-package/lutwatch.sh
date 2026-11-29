#!/bin/sh
# lutwatch — auto-develop new photos with the active 3D LUT (NX300M)
# Runs from autoexec.sh; polls the DCIM tree and grades new JPEGs.
#
# Active-look resolution (per poll cycle, so changes apply without a restart):
#   1. LUT env var (explicit override, wins forever)
#   2. /mnt/mmc/luts/ACTIVE — one line, full .cube path
#      (written by the on-camera picker or by hand)
#   3. /mnt/mmc/luts/velvia.cube (card default)
#   4. /usr/share/nx300m-companion/luts/velvia.cube (custom-firmware copy)

DCIM=${DCIM:-/mnt/mmc/DCIM}
ACTIVE_F=/mnt/mmc/luts/ACTIVE
CARD_DEFAULT=/mnt/mmc/luts/velvia.cube
FW_DEFAULT=/usr/share/nx300m-companion/luts/velvia.cube
STAMP=/tmp/.lutstamp
QUALITY=95

# nxlut binary: SD-card copy wins, else the custom-firmware copy
NXLUT=/mnt/mmc/nxlut
[ -x "$NXLUT" ] || NXLUT=/usr/bin/nxlut

# first run: don't grade the whole card, just mark existing files
[ -f "$STAMP" ] || touch "$STAMP"

while true; do
    # resolve the active look fresh EVERY cycle (env LUT still wins)
    CUR="${LUT:-}"
    if [ -z "$CUR" ]; then
        if [ -f "$ACTIVE_F" ]; then
            CUR=$(cat "$ACTIVE_F")
        elif [ -f "$CARD_DEFAULT" ]; then
            CUR="$CARD_DEFAULT"
        else
            CUR="$FW_DEFAULT"
        fi
    fi
    if [ -f "$CUR" ] && [ -d "$DCIM" ]; then
        rm -f /tmp/.lutpending
        # Samsung writes SAM_xxxx.JPG (uppercase) — match all cases.
        # Idempotent: skips photos that already have a _LUT sibling.
        find "$DCIM" \( -name "*.jpg" -o -name "*.JPG" -o -name "*.jpeg" -o -name "*.JPEG" \) ! -name "*_LUT.*" -newer "$STAMP" 2>/dev/null | while read -r f; do
            d=$(dirname "$f")
            b=$(basename "$f" | sed 's/\.[Jj][Pp][Ee]*[Gg]$//')
            out="$d/${b}_LUT.jpg"
            [ -f "$out" ] && continue
            # skip files still being written (< 5s old) — mark pending so the
            # stamp does NOT advance past them (they get retried next cycle)
            age=$(( $(date +%s) - $(stat -c %Y "$f" 2>/dev/null || echo 0) ))
            if [ "$age" -lt 5 ]; then
                touch /tmp/.lutpending
                continue
            fi
            "$NXLUT" "$f" "$CUR" "$out" -q $QUALITY >> /mnt/mmc/lut.log 2>&1
        done
        # advance the stamp only when nothing was left pending, otherwise
        # young files would be skipped forever
        [ -f /tmp/.lutpending ] || touch "$STAMP"
    fi
    sleep 10
done
