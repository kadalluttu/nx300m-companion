#!/bin/sh
FN=/mnt/mmc/autoexec.log
run() { echo -e "\n----> $@" >> $FN; "$@" >> $FN 2>&1; echo "" >> $FN; }

run date
run id

# root shell services (from samsung-nx-hacks)
mkdir -p /dev/pts
mount -t devpts none /dev/pts
inetd /mnt/mmc/inetd.conf

# LUT auto-developer: grades new photos with the active look
# (switch on-camera: double-press TRASH -> LUT picker)
/mnt/mmc/lutwatch.sh &

# LUT picker trigger daemon (double-press TRASH)
/mnt/mmc/picker-launch.sh &

# auto-stack 5MP burst sequences (NxStack night mode)
/mnt/mmc/stackwatch.sh &

# direct Wi-Fi join (edit wifi.conf on the card to enable)
/mnt/mmc/wifi.sh &

# launch the companion EFL app on the camera display
# (SD-card copy wins; custom-firmware copy at /usr/bin/nxhello as fallback)
(
  sleep 12   # wait for X + di-camera-app to come up
  export DISPLAY=:0
  export ELM_THEME=tizen-hd
  HELLO=/mnt/mmc/hello
  [ -x "$HELLO" ] || HELLO=/usr/bin/nxhello
  "$HELLO" &
) &

(sleep 30; netstat -npa >> $FN) &
