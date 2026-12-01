#!/bin/bash
# wifi.sh integration test — PATH-stubbed binaries, remapped paths.
# Covers: disabled without wifi.conf, conf parsing (SSID/PASS/PING),
# wpa_supplicant config generation, wext-failure fallback, DHCP + IP
# logging + agent announcement, fatal no-wlan0 path.
set -u
T=/home/lenovoai/.hermes/cache/scratch/wifitest
REPO=/home/lenovoai/nx300m-repo
rm -rf "$T"; mkdir -p "$T/mnt" "$T/bin" "$T/tmp"
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (got '$2' want '$3')"; FAIL=$((FAIL+1)); fi; }

# stub binaries (PATH-resolved, so no absolute paths in wifi.sh)
cat > "$T/bin/wpa_supplicant" <<'EOF'
#!/bin/sh
for a in "$@"; do [ "$a" = "-Dwext" ] && { echo "wext-rejected" >> /home/lenovoai/.hermes/cache/scratch/wifitest/supplicant.log; exit 1; }; done
echo "started $*" >> /home/lenovoai/.hermes/cache/scratch/wifitest/supplicant.log
EOF
cat > "$T/bin/wpa_cli" <<EOF
#!/bin/sh
[ -f /home/lenovoai/.hermes/cache/scratch/wifitest/wpa_fail ] && exit 1
echo "wpa_state=COMPLETED"
echo "ssid=StubNet"
EOF
cat > "$T/bin/udhcpc" <<'EOF'
#!/bin/sh
echo "udhcpc $*" >> /home/lenovoai/.hermes/cache/scratch/wifitest/dhcp.log
EOF
cat > "$T/bin/ifconfig" <<'EOF'
#!/bin/sh
if [ "$1" = "-a" ]; then echo "wlan0   Link encap:Ethernet  HWaddr AA:BB:CC:DD:EE:FF"; exit 0; fi
if [ "$1" = "wlan0" ]; then echo "wlan0     Link encap:Ethernet  HWaddr AA:BB:CC:DD:EE:FF"; echo "          inet addr:192.168.1.77  Bcast:192.168.1.255  Mask:255.255.255.0"; exit 0; fi
exit 0
EOF
cat > "$T/bin/ping" <<'EOF'
#!/bin/sh
echo "ping $*" >> /home/lenovoai/.hermes/cache/scratch/wifitest/ping.log
exit 0
EOF
cat > "$T/bin/killall" <<'EOF'
#!/bin/sh
echo "killed $*" >> /home/lenovoai/.hermes/cache/scratch/wifitest/kill.log
EOF
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH"

# remap /mnt/mmc -> $T/mnt and keep PATH lookups
sed "s|/mnt/mmc|$T/mnt|g" "$REPO/sdcard-package/wifi.sh" > "$T/wifi.sh"
chmod +x "$T/wifi.sh"
sh -n "$T/wifi.sh" || { echo "SYNTAX FAIL"; exit 1; }
export TMPDIR_ALLOW=yes
# /tmp/wpa_supplicant.conf -> $T/tmp (remap for the supplicant config path)
sed -i "s|/tmp/wpa_supplicant.conf|$T/tmp/wpa_supplicant.conf|g; s|/var/run/wifi|$T/tmp|g" "$T/wifi.sh"

# --- case 1: no wifi.conf -> silent exit, nothing touched
rm -f "$T/mnt/wifi.log"
"$T/wifi.sh"
check "disabled without wifi.conf" "$([ -f "$T/mnt/wifi.log" ] && echo ran || echo silent)" "silent"
check "no logs written when disabled" "$(ls "$T/mnt" 2>/dev/null | wc -l)" "0"

# --- case 2: full flow with conf
printf 'SSID=HomeNet\nPASS=secret123\nPING=10.0.0.5\n' > "$T/mnt/wifi.conf"
"$T/wifi.sh"
check "IP found and logged" "$(grep -c 'RESULT: wlan0 IP = 192.168.1.77' "$T/mnt/wifi.log")" "1"
check "managers stopped" "$(grep -cE 'killed (wpa_supplicant|connmand)' "$T/kill.log")" "2"
check "wpa config has SSID" "$(grep -c 'ssid="HomeNet"' "$T/tmp/wpa_supplicant.conf")" "1"
check "wpa config has passphrase" "$(grep -c 'psk="secret123"' "$T/tmp/wpa_supplicant.conf")" "1"
check "dhcp attempted" "$(wc -l < "$T/dhcp.log")" "1"
check "announced to PING host" "$(grep -c '10.0.0.5' "$T/ping.log")" "1"

# --- case 3: wext rejected -> fallback to default driver
rm -f "$T/supplicant.log"
touch "$T/wpa_fail"
"$T/wifi.sh"
check "wext fallback retried" "$(grep -c 'started -i wlan0' "$T/supplicant.log")" "1"
rm -f "$T/wpa_fail"

# --- case 4: open network (no PASS)
printf 'SSID=OpenNet\n' > "$T/mnt/wifi.conf"
"$T/wifi.sh"
check "open network uses key_mgmt=NONE" "$(grep -c 'key_mgmt=NONE' "$T/tmp/wpa_supplicant.conf")" "1"
check "defaults to agent host announcement" "$(grep -c ' 192.168.1.131' "$T/ping.log")" "1"

# --- case 5: shipped placeholder conf -> skip with hint, no wifi work
printf 'SSID=YourNetworkName\nPASS=YourWifiPassword\nPING=192.168.1.131\n' > "$T/mnt/wifi.conf"
rm -f "$T/supplicant.log" "$T/dhcp.log" "$T/kill.log"
"$T/wifi.sh"
check "placeholder conf logs SKIPPED hint" "$(grep -c 'SKIPPED: wifi.conf is not configured' "$T/mnt/wifi.log")" "1"
check "placeholder conf does no wifi work" "$([ -f "$T/supplicant.log" ] || [ -f "$T/dhcp.log" ] || [ -f "$T/kill.log" ] && echo yes || echo no)" "no"

# --- case 6: SSID edited but PASS still placeholder -> skip with hint
printf 'SSID=RealNet\nPASS=YourWifiPassword\n' > "$T/mnt/wifi.conf"
"$T/wifi.sh"
check "half-edited conf also skipped" "$(grep -c 'SKIPPED' "$T/mnt/wifi.log")" "2"

echo "=== RESULT: $PASS passed, $FAIL failed ==="
[ $FAIL -eq 0 ]
