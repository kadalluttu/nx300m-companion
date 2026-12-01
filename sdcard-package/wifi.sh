#!/bin/sh
# wifi.sh — join a Wi-Fi network directly, no camera app involved.
#
# The NX300M has no generic "connect to Wi-Fi" menu (only app-bound
# features), but the underlying Linux stack is complete. This script
# takes over wlan0: stops connman/wpa_supplicant (the stock managers
# that tie Wi-Fi to camera apps and tear it down when they close),
# associates with YOUR network, gets an IP, and pings the agent host
# so it can be found via ARP.
#
# Setup: edit /mnt/mmc/wifi.conf on the card (ships with the package,
# placeholder values = disabled until you edit them):
#     SSID=MyNetworkName
#     PASS=MyPassword
#     PING=192.168.1.131   (optional: host to announce itself to)
# Delete the file to disable. WPA/WPA2-PSK, 2.4 GHz networks only
# (the camera's radio is 2.4 GHz).
#
# Logs: /mnt/mmc/wifi.log

CONF=/mnt/mmc/wifi.conf
LOG=/mnt/mmc/wifi.log

[ -f "$CONF" ] || exit 0

SSID=""; PASS=""; PINGHOST=""
while IFS='=' read -r k v; do
    case "$k" in
        SSID) SSID="$v" ;;
        PASS) PASS="$v" ;;
        PING) PINGHOST="$v" ;;
    esac
done < "$CONF"
[ -z "$PINGHOST" ] && PINGHOST=192.168.1.131

# placeholder/empty values = not configured yet: skip with a hint
if [ -z "$SSID" ] || [ "$SSID" = "YourNetworkName" ] || [ "$PASS" = "YourWifiPassword" ]; then
    {
    echo "==== $(date) wifi.sh ===="
    echo "SKIPPED: wifi.conf is not configured yet (empty or placeholder values)."
    echo "Edit /mnt/mmc/wifi.conf (SSID=, PASS=) or delete it to disable Wi-Fi."
    } >> "$LOG"
    exit 0
fi

{
echo "==== $(date) wifi.sh start ===="

# wait for the wireless interface (driver may load late)
i=0
while [ $i -lt 30 ]; do
    ifconfig -a 2>/dev/null | grep -q "^wlan0" && break
    i=$((i+1)); sleep 1
done
ifconfig -a 2>/dev/null | grep -q "^wlan0" || {
    echo "FATAL: no wlan0 interface after 30s"
    echo "--- ifconfig -a ---"; ifconfig -a
    exit 1
}

# stop the stock managers: they hold wlan0 and tear the connection
# down when no camera Wi-Fi app is active
killall wpa_supplicant 2>/dev/null
killall connmand 2>/dev/null
sleep 1

ifconfig wlan0 up

# build the supplicant config (quoted psk = passphrase, wpa derives key)
if [ -n "$PASS" ]; then
    NET="    psk=\"$PASS\""
else
    NET="    key_mgmt=NONE"
fi
cat > /tmp/wpa_supplicant.conf <<WPA
ctrl_interface=/var/run/wifi
ap_scan=1
network={
    ssid="$SSID"
    scan_ssid=1
$NET
}
WPA

# associate (wext first — the NX300 family driver interface —
# then the default if wext is rejected)
echo "--- wpa_supplicant wext ---"
wpa_supplicant -Dwext -i wlan0 -c /tmp/wpa_supplicant.conf -B
sleep 4
wpa_cli -i wlan0 status 2>/dev/null | grep -E "wpa_state|ssid" || true
if ! wpa_cli -i wlan0 status 2>/dev/null | grep -q "wpa_state=COMPLETED"; then
    echo "--- wext failed, retrying default driver ---"
    killall wpa_supplicant 2>/dev/null; sleep 1
    wpa_supplicant -i wlan0 -c /tmp/wpa_supplicant.conf -B
    sleep 4
    wpa_cli -i wlan0 status 2>/dev/null | grep -E "wpa_state|ssid" || true
fi

# DHCP
echo "--- udhcpc ---"
udhcpc -i wlan0 -n -q -t 12 -T 2 2>&1 | tail -3

IP=$(ifconfig wlan0 | awk '/inet addr/{print substr($2,6)}')
echo "RESULT: wlan0 IP = ${IP:-NONE}"

# announce to the agent host (it finds us in its ARP table)
if [ -n "$IP" ] && [ "$IP" != "NONE" ]; then
    ping -c 3 -W 2 "$PINGHOST" >/dev/null 2>&1
    echo "announced to $PINGHOST; telnet on port 23 is waiting"
fi
echo "==== $(date) wifi.sh done ===="
} >> "$LOG" 2>&1
