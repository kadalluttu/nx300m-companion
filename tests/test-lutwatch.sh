#!/bin/bash
# lutwatch.sh integration test — runs a real daemon cycle timeline against a
# stubbed environment. Verifies: .JPG/.jpg/.jpeg matching, backdated-file
# skip, age-guard race retry (the stamp fix), idempotency, ACTIVE switching.
set -u
T=/home/lenovoai/.hermes/cache/scratch/lwtest
rm -rf "$T"; mkdir -p "$T/mnt/luts" "$T/mnt/DCIM/100PHOTO" "$T/bin"
export PATH_OLD="$PATH"

# stub nxlut: logs the call, produces the output file
cat > "$T/mnt/nxlut" <<'STUB'
#!/bin/sh
echo "GRADE $(basename "$1") -> $(basename "$3") LUT=$(basename "$2")" >> /home/lenovoai/.hermes/cache/scratch/lwtest/grade.log
cp "$1" "$3"
STUB
chmod +x "$T/mnt/nxlut"

echo "fake" > "$T/mnt/luts/velvia.cube"
echo "fake" > "$T/mnt/luts/acros.cube"

# test copy: remap /mnt/mmc -> $T/mnt, speed up the poll
sed "s|/mnt/mmc|$T/mnt|g; s|sleep 10|sleep 2|" \
    /home/lenovoai/nx300m-repo/sdcard-package/lutwatch.sh > "$T/lw.sh"
chmod +x "$T/lw.sh"

rm -f /tmp/.lutstamp /tmp/.lutpending "$T/grade.log" "$T/mnt/lut.log"

cd "$T"
./lw.sh > daemon.out 2>&1 &
DPID=$!
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (got '$2' want '$3')"; FAIL=$((FAIL+1)); fi; }

sleep 0.6
# photo older than daemon start -> must NOT be graded
touch -d '60 seconds ago' "$T/mnt/DCIM/100PHOTO/SAM_0001.JPG"
# fresh photos -> will pass age guard after ~6s
touch "$T/mnt/DCIM/100PHOTO/SAM_0002.JPG"

sleep 7   # ~3 poll cycles: young file retried until age>=5, then graded
touch "$T/mnt/DCIM/100PHOTO/SAM_0003.jpg"      # lowercase
touch "$T/mnt/DCIM/100PHOTO/SAM_0004.JPEG"     # .JPEG variant
# idempotency: pre-existing _LUT output must prevent regrade
echo x > "$T/mnt/DCIM/100PHOTO/SAM_0005_LUT.jpg"
touch "$T/mnt/DCIM/100PHOTO/SAM_0005.JPG"

sleep 6   # let cycles process them
N02=$(grep -c "SAM_0002" grade.log || true)
N03=$(grep -c "SAM_0003" grade.log || true)
N04=$(grep -c "SAM_0004" grade.log || true)
N05=$(grep -c "SAM_0005" grade.log || true)
N01=$(grep -c "SAM_0001" grade.log || true)
check "fresh .JPG graded exactly once (race retry)" "$N02" "1"
check "lowercase .jpg graded" "$N03" "1"
check ".JPEG variant graded" "$N04" "1"
check "existing _LUT prevents regrade" "$N05" "0"
check "photo older than boot NOT graded" "$N01" "0"

# ACTIVE switch -> next photo uses the new look
echo "$T/mnt/luts/acros.cube" > "$T/mnt/luts/ACTIVE"
touch "$T/mnt/DCIM/100PHOTO/SAM_0006.JPG"
sleep 8   # age guard + cycle
check "ACTIVE look switch" "$(grep "SAM_0006" grade.log | grep -c 'LUT=acros.cube')" "1"

# stability: more cycles must not duplicate any grade
sleep 6
check "no duplicate grades over time" "$(grep -c "GRADE" grade.log)" "4"

kill $DPID 2>/dev/null
echo "=== RESULT: $PASS passed, $FAIL failed ==="
cat grade.log
[ $FAIL -eq 0 ]
