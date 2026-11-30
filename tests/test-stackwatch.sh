#!/bin/bash
# stackwatch.sh integration test — runs a real (path-stubbed) daemon on a
# scripted burst timeline with a stub nxstack, plus a capstone pass with
# the REAL ARM nxstack binary under qemu (full pipeline).
# Covers: 20MP ignored, burst grouping+stacking, young-file retry,
# STACK_MAX immediate, short-group drop, no re-stacks, real-binary run.
set -u
T=/home/lenovoai/.hermes/cache/scratch/swtest
REPO=/home/lenovoai/nx300m-repo
R=~/nx300m-firmware/custom-firmware/staging/571445971/rootdir
Q=~/qemu-test/qemu-extract/usr/bin/qemu-arm-static
rm -rf "$T"; mkdir -p "$T/mnt/luts" "$T/mnt/DCIM/100PHOTO"
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (got '$2' want '$3')"; FAIL=$((FAIL+1)); fi; }

# stub nxstack: --size by name convention, stack-calls logged + fake output
cat > "$T/mnt/nxstack" <<'STUB'
#!/bin/sh
if [ "$1" = "--size" ]; then
    case "$2" in
        *MP5*)  echo "2736x1824"; exit 0;;
        *MP20*) echo "5472x3648"; exit 0;;
        *) exit 1;;
    esac
fi
echo "STACKCALL $*" >> /home/lenovoai/.hermes/cache/scratch/swtest/stackcalls.log
out=""; prev=""
for a in "$@"; do [ "$prev" = "-o" ] && out="$a"; prev="$a"; done
echo fake > "$out"
STUB
chmod +x "$T/mnt/nxstack"

sed -e "s|/mnt/mmc|$T/mnt|g" "$REPO/sdcard-package/stackwatch.sh" > "$T/sw.sh"
chmod +x "$T/sw.sh"
sh -n "$T/sw.sh" || { echo "SYNTAX FAIL"; exit 1; }
rm -f /tmp/.stackstamp /tmp/.stackpending "$T/stackcalls.log" "$T/mnt/stack.log"

cd "$T"
POLL=1 STACK_MIN=3 STACK_MAX=30 ./sw.sh > daemon.out 2>&1 &
DPID=$!
cleanup() { kill $DPID 2>/dev/null; }
trap cleanup EXIT

DC="$T/mnt/DCIM/100PHOTO"
mk() { echo x > "$DC/$1"; touch -d '30 seconds ago' "$DC/$1"; }

sleep 1.5
# 1) a 20MP single must never stack (fresh file; age-guard takes ~6s)
echo x > "$DC/SAM_0001MP20.JPG"
sleep 8
check "20MP single ignored" "$(grep -c STACKCALL "$T/stackcalls.log" 2>/dev/null || echo 0)" "0"

# 2) a 6-frame burst: stacked once, correct name, all frames
#    (fresh files: age-guard ~5s, add cycle, quiet cycle, stack)
for i in 1 2 3 4 5 6; do echo x > "$DC/SAM_01${i}MP5.JPG"; sleep 0.2; done
sleep 10
check "burst stacked exactly once" "$(grep -c 'stacking 6 frames' "$T/mnt/stack.log" 2>/dev/null || echo 0)" "1"
check "output named after first frame" "$([ -f "$DC/SAM_011MP5_STACK.jpg" ] && echo 1)" "1"
check "all 6 frames passed to nxstack" "$(grep STACKCALL "$T/stackcalls.log" | grep -o 'SAM_01[0-9]MP5.JPG' | sort -u | wc -l)" "6"

# 3) more quiet cycles -> no re-stack
sleep 3
check "no re-stack of the same burst" "$(grep -c 'stacking' "$T/mnt/stack.log")" "1"

# 4) young file (<5s): retried, not lost
echo y > "$DC/SAM_0201MP5.JPG"; echo y > "$DC/SAM_0202MP5.JPG"; echo y > "$DC/SAM_0203MP5.JPG"
sleep 9
check "young files retried and stacked" "$(grep -c 'stacking 3 frames' "$T/mnt/stack.log")" "1"

# 5) short group (2 frames) dropped, never stacked
echo y > "$DC/SAM_0301MP5.JPG"; echo y > "$DC/SAM_0302MP5.JPG"
sleep 9
check "2-frame group dropped (total stacks still 2)" "$(grep -c 'stacking' "$T/mnt/stack.log")" "2"
check "no 2-frame stack happened" "$(grep -c 'stacking 2 frames' "$T/mnt/stack.log")" "0"

# 6) STACK_MAX: immediate stack without waiting for quiet (fresh daemon;
#    daemon FIRST, then files — a fresh stamp postdates pre-existing files)
kill $DPID 2>/dev/null; sleep 0.3
rm -f /tmp/.stackstamp /tmp/.stackpending
POLL=1 STACK_MIN=3 STACK_MAX=4 ./sw.sh > daemon2.out 2>&1 &
DPID=$!
sleep 1.2
for i in 1 2 3 4; do echo x > "$DC/SAM_04${i}MP5.JPG"; sleep 0.2; done
sleep 9
check "STACK_MAX triggers immediately" "$(grep -c 'stacking 4 frames' "$T/mnt/stack.log")" "1"
kill $DPID 2>/dev/null; sleep 0.3

# 7) CAPSTONE: the REAL ARM nxstack under qemu, full pipeline
rm -f /tmp/.stackstamp /tmp/.stackpending "$T/mnt/stack.log"
cat > "$T/mnt/nxstack" <<'QWRAP'
#!/bin/sh
exec env -u LD_LIBRARY_PATH HOME=/root LC_ALL=C \
    /home/lenovoai/qemu-test/qemu-extract/usr/bin/qemu-arm-static \
    -L /home/lenovoai/nx300m-firmware/custom-firmware/staging/571445971/rootdir \
    /home/lenovoai/nx300m-repo/nxstack/nxstack "$@"
QWRAP
chmod +x "$T/mnt/nxstack"
POLL=1 STACK_MIN=3 STACK_MAX=30 ./sw.sh > daemon3.out 2>&1 &
DPID=$!
sleep 1.2
S=/home/lenovoai/.hermes/cache/scratch/nxstack
for i in 0 1 2 3; do
    cp "$S/full5mp/f_000$i.jpg" "$DC/SAM_90$(($i+1))MP5.JPG"
done
for i in $(seq 1 40); do
    sleep 2
    [ -f "$DC/SAM_901MP5_STACK.jpg" ] && break
done
if [ -f "$DC/SAM_901MP5_STACK.jpg" ]; then
    sz=$("$T/mnt/nxstack" --size "$DC/SAM_901MP5_STACK.jpg")
    check "capstone: real nxstack output correct size" "$sz" "2736x1824"
else
    check "capstone: real nxstack output produced" "missing" "produced"
fi
kill $DPID 2>/dev/null

echo "=== RESULT: $PASS passed, $FAIL failed ==="
[ $FAIL -eq 0 ]
