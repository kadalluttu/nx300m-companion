#!/bin/bash
# picker-launch.sh trigger test — feeds fake xinput lines through the real
# matching logic. Verifies: double-press fires, single press doesn't,
# releases/other keys ignored, >2s gap resets the pair.
set -u
T=/home/lenovoai/.hermes/cache/scratch/pltest
rm -rf "$T"; mkdir -p "$T/mnt"
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (got '$2' want '$3')"; FAIL=$((FAIL+1)); fi; }

# stub "lutpicker" that logs its invocation
cat > "$T/mnt/lutpicker" <<'STUB'
#!/bin/sh
echo "LAUNCH DISPLAY=$DISPLAY THEME=$ELM_THEME" >> /home/lenovoai/.hermes/cache/scratch/pltest/launch.log
STUB
chmod +x "$T/mnt/lutpicker"
echo 91 > "$T/mnt/picker-key"

# test copy: remap paths, swap xinput for a fake line feeder, sleep 1 -> 0.3
sed -e "s|/mnt/mmc|$T/mnt|g" \
    -e "s|xinput test keyboard1|cat '$T/events.txt'|" \
    -e 's|sleep 1$|sleep 0.3|' \
    /home/lenovoai/nx300m-repo/sdcard-package/picker-launch.sh > "$T/pl.sh"
chmod +x "$T/pl.sh"
sh -n "$T/pl.sh" || { echo "SYNTAX FAIL"; exit 1; }

run_events() {  # $1 = events file content, run the daemon until EOF
    rm -f "$T/launch.log"
    cd "$T" && timeout 20 ./pl.sh >/dev/null 2>&1
    sleep 1   # the launch subshell sleeps 0.3s before exec'ing the stub
    [ -f launch.log ] && wc -l < launch.log || echo 0
}

# --- case 1: double-press within 2s -> exactly one launch
cat > "$T/events.txt" <<'EOF'
key press 135 (w)
key press 91 (w)
key release 91 (w)
key press 91 (w)
EOF
N=$(run_events)
check "double-press TRASH launches picker once" "$N" "1"
check "launch carries DISPLAY=:0" "$(grep -c 'DISPLAY=:0' $T/launch.log 2>/dev/null || echo 0)" "1"
check "launch carries tizen-hd theme" "$(grep -c 'THEME=tizen-hd' $T/launch.log 2>/dev/null || echo 0)" "1"

# --- case 2: single press only -> no launch
cat > "$T/events.txt" <<'EOF'
key press 91 (w)
key release 91 (w)
EOF
N=$(run_events)
check "single press does NOT launch" "$N" "0"

# --- case 3: release lines never trigger
cat > "$T/events.txt" <<'EOF'
key release 91 (w)
key release 91 (w)
key release 91 (w)
EOF
N=$(run_events)
check "release events ignored" "$N" "0"

# --- case 4: slow double press (> 2s apart) -> no launch
cat > "$T/events.txt" <<'EOF'
key press 91 (w)
EOF
rm -f "$T/launch.log"
cd "$T" && ./pl.sh >/dev/null 2>&1 &
DP=$!
sleep 0.4
echo "key press 91 (w)" > "$T/events.txt"   # overwrite won't help a cat...
# instead: kill and use a timed feeder
kill $DP 2>/dev/null; wait $DP 2>/dev/null
cat > "$T/feeder.sh" <<'EOF'
echo "key press 91 (w)"; sleep 3; echo "key press 91 (w)"; sleep 3
EOF
sed -i "s|cat '$T/events.txt'|sh '$T/feeder.sh'|" "$T/pl.sh"
rm -f "$T/launch.log"
cd "$T" && timeout 20 ./pl.sh >/dev/null 2>&1
N=$([ -f launch.log ] && wc -l < launch.log || echo 0)
check "presses >2s apart do NOT launch" "$N" "0"

# --- case 5: configurable key honored (picker-key = 135)
echo 135 > "$T/mnt/picker-key"
cat > "$T/feeder.sh" <<'EOF'
echo "key press 91 (w)"; echo "key press 135 (w)"; echo "key press 135 (w)"; sleep 2
EOF
rm -f "$T/launch.log"
cd "$T" && timeout 20 ./pl.sh >/dev/null 2>&1
N=$([ -f launch.log ] && wc -l < launch.log || echo 0)
check "custom trigger key honored" "$N" "1"

echo "=== RESULT: $PASS passed, $FAIL failed ==="
[ $FAIL -eq 0 ]
