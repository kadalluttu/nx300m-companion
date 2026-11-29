#!/bin/sh
# lutwatch — auto-develop new photos with the active 3D LUT (NX300M)
# Runs from autoexec.sh; polls the DCIM tree and grades new JPEGs.
# Configure: put .cube files in /mnt/mmc/luts/ and select one below.

DCIM=${DCIM:-/mnt/mmc/DCIM}
# Active look: env override wins, then the ACTIVE file (written by the
# on-camera LUT picker — double-press TRASH), then the velvia default.
ACTIVE_F=/mnt/mmc/luts/ACTIVE
if [ -z "$LUT" ]; then
    LUT=/mnt/mmc/luts/velvia.cube
    [ -f "$ACTIVE_F" ] && LUT=$(cat "$ACTIVE_F")
fi
STAMP=/tmp/.lutstamp
QUALITY=95

# nxlut binary: SD-card copy wins, else the custom-firmware copy
NXLUT=/mnt/mmc/nxlut
[ -x "$NXLUT" ] || NXLUT=/usr/bin/nxlut

# LUT file: card luts/ wins, else the custom-firmware LUT library
[ -f "$LUT" ] || LUT=/usr/share/nx300m-companion/luts/velvia.cube

# first run: don't grade the whole card, just mark existing files
[ -f "$STAMP" ] || touch "$STAMP"

while true; do
    if [ -f "$LUT" ] && [ -d "$DCIM" ]; then
        # Samsung writes SAM_xxxx.JPG (uppercase) — match both cases
        find "$DCIM" \( -name "*.jpg" -o -name "*.JPG" -o -name "*.jpeg" -o -name "*.JPEG" \) ! -name "*_LUT.*" -newer "$STAMP" 2>/dev/null | while read -r f; do
            d=$(dirname "$f")
            b=$(basename "$f" | sed 's/\.[Jj][Pp][Ee]*[Gg]$//')
            # skip files still being written (< 5s old)
            age=$(( $(date +%s) - $(stat -c %Y "$f" 2>/dev/null || echo 0) ))
            [ "$age" -lt 5 ] && continue
            "$NXLUT" "$f" "$LUT" "$d/${b}_LUT.jpg" -q $QUALITY >> /mnt/mmc/lut.log 2>&1
        done
        touch "$STAMP"
    fi
    sleep 10
done
