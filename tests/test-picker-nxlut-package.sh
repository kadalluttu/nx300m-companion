#!/bin/bash
# lutpicker + nxlut + package validation (qemu-based)
set -u
S=/home/lenovoai/.hermes/cache/scratch
R=~/nx300m-firmware/custom-firmware/staging/571445971/rootdir
Q=~/qemu-test/qemu-extract/usr/bin/qemu-arm-static
REPO=/home/lenovoai/nx300m-repo
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (got '$2' want '$3')"; FAIL=$((FAIL+1)); fi; }
runq() { env -u LD_LIBRARY_PATH HOME=/root LC_ALL=C ELM_ENGINE=buffer ELM_THEME=tizen-hd DISPLAY= timeout 20 "$Q" -L "$R" "$@"; }

echo "--- TEST 3: lutpicker matrix ---"
FL=$S/fakeluts
rm -f $FL/ACTIVE
for n in acros astia classic_chrome classic_neg eterna provia velvia warm_film; do echo "LUT_3D_SIZE 33" > $FL/$n.cube; done

# 3a: all 8 items apply + write ACTIVE + exit 0
ok=0
for i in 1 2 3 4 5 6 7 8; do
    rm -f $FL/ACTIVE
    env -u LD_LIBRARY_PATH HOME=/root LC_ALL=C ELM_ENGINE=buffer ELM_THEME=tizen-hd DISPLAY= \
        LUTSDIR=$FL NX_AUTOTEST=$i NX_NO_RESTART=1 NX_SHOT=$S/pv_$i.raw \
        timeout 20 "$Q" -L "$R" $REPO/hello-efl/lutpicker >/dev/null 2>&1
    rc=$?
    if [ $rc -eq 0 ] && [ -f $FL/ACTIVE ]; then ok=$((ok+1)); fi
done
check "all 8 picker items apply+persist" "$ok" "8"

# 3b: fallback chain — bogus LUTSDIR -> firmware luts (8 cubes in staging tree)
n=$(env -u LD_LIBRARY_PATH HOME=/root LC_ALL=C ELM_ENGINE=buffer ELM_THEME=tizen-hd DISPLAY= \
    LUTSDIR=/nonexistent NX_NO_RESTART=1 NX_AUTOTEST=8 NX_SHOT=$S/pv_fb.raw \
    timeout 20 "$Q" -L "$R" $REPO/hello-efl/lutpicker 2>&1 | grep -oE "^luts: [0-9]+" | grep -oE "[0-9]+")
check "bogus LUTSDIR falls back to firmware luts (8 found)" "$n" "8"

# 3c: empty card luts dir -> firmware fallback keeps the app working
mkdir -p $S/emptyluts && rm -f $S/emptyluts/*
env -u LD_LIBRARY_PATH HOME=/root LC_ALL=C ELM_ENGINE=buffer ELM_THEME=tizen-hd DISPLAY= \
    LUTSDIR=$S/emptyluts timeout 20 "$Q" -L "$R" $REPO/hello-efl/lutpicker >/dev/null 2>&1
check "empty card luts falls back to firmware luts (exit 0)" "$?" "0"

# 3d: garbage ACTIVE content -> no crash, still lists
echo "garbage path here" > $FL/ACTIVE
env -u LD_LIBRARY_PATH HOME=/root LC_ALL=C ELM_ENGINE=buffer ELM_THEME=tizen-hd DISPLAY= \
    LUTSDIR=$FL NX_NO_RESTART=1 NX_SHOT=$S/pg.raw timeout 20 "$Q" -L "$R" $REPO/hello-efl/lutpicker >/dev/null 2>&1
check "garbage ACTIVE does not crash" "$?" "0"
rm -f $FL/ACTIVE

echo "--- TEST 4: nxlut with all 8 shipped LUTs (real JPEG) ---"
/usr/bin/python3 -c "
from PIL import Image
import random
random.seed(7)
im = Image.new('RGB', (96, 64))
px = im.load()
for y in range(64):
    for x in range(96):
        px[x, y] = (x*255//95, y*255//63, (x+y)*255//159)
im.save('$S/vtest_input.JPG', quality=92)   # uppercase like the camera
print('input ready')
"
ok=0
for c in $REPO/sdcard-package/luts/*.cube; do
    name=$(basename "$c" .cube)
    rm -f $S/vout_$name.jpg
    runq $REPO/sdcard-package/nxlut $S/vtest_input.JPG "$c" $S/vout_$name.jpg -q 92 >/dev/null 2>&1
    /usr/bin/python3 -c "
from PIL import Image; import sys
try:
    a = Image.open('$S/vtest_input.JPG').convert('RGB'); b = Image.open('$S/vout_$name.jpg').convert('RGB')
    assert a.size == b.size
    pa, pb = a.load(), b.load()
    diff = sum(1 for y in range(0,64,4) for x in range(0,96,4) if pa[x,y] != pb[x,y])
    sys.exit(0 if diff > 50 else 1)   # must actually change the image
except Exception:
    sys.exit(1)
" && ok=$((ok+1))
done
check "all 8 LUTs grade a real JPEG (valid + changed)" "$ok" "8"

echo "--- TEST 5: package integrity ---"
Z=$REPO/sdcard-package.zip
check "zip exists" "$([ -f $Z ] && echo 1)" "1"
n=$(/usr/bin/python3 -c "import zipfile; print(len(zipfile.ZipFile('$Z').namelist()))")
check "zip has 16 files" "$n" "16"
n=$(/usr/bin/python3 -c "
import zipfile
z = zipfile.ZipFile('$Z')
bad = [i.filename for i in z.infolist() if i.filename.endswith(('.sh',)) and not (i.external_attr >> 16) & 0o111]
print(len(bad))
")
check "all .sh in zip are executable" "$n" "0"
n=$(/usr/bin/python3 -c "
import zipfile
z = zipfile.ZipFile('$Z')
cr = [i.filename for i in z.infolist() if i.filename.endswith(('.sh','.txt')) and b'\r' in z.read(i.filename)]
print(len(cr))
")
check "no CRLF line endings" "$n" "0"
file $REPO/sdcard-package/nxlut $REPO/sdcard-package/hello $REPO/sdcard-package/lutpicker 2>/dev/null | grep -c "ARM" > /tmp/armcount
check "3 ARM binaries valid" "$(cat /tmp/armcount)" "3"
strings $REPO/sdcard-package/hello | grep -q "^Close$" && r=1 || r=0
check "hello binary is v2 (Close button)" "$r" "1"
sh -n $REPO/sdcard-package/autoexec.sh && sh -n $REPO/sdcard-package/lutwatch.sh && sh -n $REPO/sdcard-package/picker-launch.sh && r=1 || r=0
check "all scripts pass sh -n" "$r" "1"

echo "=== RESULT: $PASS passed, $FAIL failed ==="
[ $FAIL -eq 0 ]
