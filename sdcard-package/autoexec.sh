#!/bin/sh
FN=/mnt/mmc/autoexec.log
run() { echo -e "\n----> $@" >> $FN; "$@" >> $FN 2>&1; echo "" >> $FN; }

run date
run id

# root shell services (from samsung-nx-hacks)
mkdir -p /dev/pts
mount -t devpts none /dev/pts
inetd /mnt/mmc/inetd.conf

# LUT auto-developer: grades new photos with luts/warm_film.cube
/mnt/mmc/lutwatch.sh &

# launch the companion EFL app on the camera display
(
  sleep 12   # wait for X + di-camera-app to come up
  export DISPLAY=:0
  export ELM_THEME=tizen-hd
  /mnt/mmc/hello &
) &

(sleep 30; netstat -npa >> $FN) &
