#!/bin/sh
# stackwatch — auto-stack 5 MP burst sequences (NxStack Phase 3)
#
# Detects burst frames landing in DCIM (the NX300M only produces
# 2736x1824 JPEGs in Burst drive mode), groups them, and merges each
# burst into <first-frame>_STACK.jpg with nxstack (global alignment).
#
# A burst is complete when a full poll cycle adds no new burst frames
# (quiet), or the frame count reaches STACK_MAX. Groups below STACK_MIN
# are dropped when they stop growing (not worth stacking).
#
# Config (env or edit): DCIM, POLL, STACK_MIN, STACK_MAX
# Logs: /mnt/mmc/stack.log

DCIM=${DCIM:-/mnt/mmc/DCIM}
NXSTACK=/mnt/mmc/nxstack
[ -x "$NXSTACK" ] || NXSTACK=/usr/bin/nxstack
BURST_SIZE=2736x1824
STACK_MIN=${STACK_MIN:-3}
STACK_MAX=${STACK_MAX:-30}
POLL=${POLL:-10}
STAMP=/tmp/.stackstamp
PENDING=/tmp/.stackpending
LOG=/mnt/mmc/stack.log

NICE=""
command -v nice >/dev/null 2>&1 && NICE="nice -n 19"

[ -f "$STAMP" ] || touch "$STAMP"
: > "$PENDING" 2>/dev/null || PENDING=/tmp/.stackpending.$$

while true; do
    rm -f "$PENDING.NEW" "$PENDING.YOUNG"

    # All new JPEGs (any case), excluding lutwatch/nxstack outputs.
    # Files younger than 5 s may still be mid-write: leave them for the
    # next cycle WITHOUT advancing the stamp past them (lutwatch lesson).
    find "$DCIM" \( -name "*.jpg" -o -name "*.JPG" -o -name "*.jpeg" -o -name "*.JPEG" \) ! -name "*_LUT.*" ! -name "*_STACK.*" -newer "$STAMP" 2>/dev/null | while read -r f; do
        age=$(( $(date +%s) - $(stat -c %Y "$f" 2>/dev/null || echo 0) ))
        if [ "$age" -lt 5 ]; then
            touch "$PENDING.YOUNG"
            continue
        fi
        sz=$("$NXSTACK" --size "$f" 2>/dev/null)
        [ "$sz" = "$BURST_SIZE" ] && echo "$f" >> "$PENDING.NEW"
    done

    newburst=0
    if [ -f "$PENDING.NEW" ]; then
        newburst=1
        while read -r f; do
            grep -qxF "$f" "$PENDING" 2>/dev/null || echo "$f" >> "$PENDING"
        done < "$PENDING.NEW"
        rm -f "$PENDING.NEW"
    fi
    [ -f "$PENDING.YOUNG" ] || touch "$STAMP"

    n=$(wc -l < "$PENDING" 2>/dev/null || echo 0)

    if [ "$n" -ge "$STACK_MIN" ]; then
        # complete when the burst stopped growing, or hit the frame budget
        if [ "$n" -ge "$STACK_MAX" ] || [ "$newburst" -eq 0 ]; then
            # SAM_xxxx.JPG names never contain spaces (camera naming);
            # sorted so frame 0 (alignment reference, output name) is the
            # chronologically first frame of the burst
            set -- $(sort "$PENDING")
            first="$1"
            out="${first%.*}_STACK.jpg"
            if [ -f "$out" ]; then
                echo "$(date) skip: $out exists" >> "$LOG"
            else
                echo "$(date) stacking $# frames -> $out" >> "$LOG"
                if $NICE "$NXSTACK" "$@" -o "$out" --mode global >> "$LOG" 2>&1; then
                    echo "$(date) done: $out" >> "$LOG"
                else
                    echo "$(date) STACK FAILED, see above" >> "$LOG"
                fi
            fi
            : > "$PENDING"
        fi
    elif [ "$n" -gt 0 ] && [ "$newburst" -eq 0 ]; then
        # short group stopped growing: drop it
        : > "$PENDING"
    fi
    sleep "$POLL"
done
