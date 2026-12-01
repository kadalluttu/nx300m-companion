NX300M — AGENT ACCESS MANUAL
============================
You are an agent with LAN access to a Samsung NX300M camera running the
nx300m-companion SD package. The camera announced itself by pinging you
(check `ip neigh` / `arp -a` for the entry that appeared at boot).

CONNECT:   telnet <camera-ip> 23     -> root shell, NO password.
SHELL:     BusyBox ash — POSIX sh ONLY (no bashisms: no [[ ]], no arrays,
           no $'...', arithmetic via $(( ))).
WIFI LOG:  /mnt/mmc/wifi.log has the join history + assigned IP.

WHAT RUNS (started by autoexec.sh at boot)
------------------------------------------
inetd          telnet :23 (root), ftp :21
lutwatch.sh    auto-grades every new photo with the active LUT
               -> *_LUT.jpg sibling ~15 s after each shot
picker-launch.sh  TRASH double-press -> on-screen LUT picker (GUI)
stackwatch.sh  auto night mode: 5 MP bursts -> *_STACK.jpg, ~1-2 min
wifi.sh        owns the Wi-Fi (direct, connman is killed — do NOT
               restart connmand or wpa_supplicant)

LOGS: /mnt/mmc/{autoexec,lut,stack,picker,wifi}.log

TOOLS
-----
nxlut <img.jpg> <lut.cube> [out.jpg]      apply a 3D LUT to a JPEG
nxlut <dir> <lut.cube>                    batch: *_LUT.jpg, skips done
nxstack <dir|files...> -o out.jpg         merge a burst (night mode)
       [--mode tripod|global] [--ev -2]    (ev: brighten dark bursts)
nxstack --size <file.jpg>                 print JPEG WxH
st key click s2                           inject keypresses (s1=half
                                          press, s2=shoot; up/down/ok/
                                          menu/fn/ev/rec/pb/wifi...)
/usr/scripts/capture.sh                   Samsung's own shoot loop
xinput test keyboard0                     watch key events live
nice -n 19 <cmd>                           run heavy work politely

LUT WORKFLOW
------------
Active look: /mnt/mmc/luts/ACTIVE (one line: full .cube path). Changes
take effect within 10 s — no restart needed. 8 looks in /mnt/mmc/luts/
(velvia is the default). Drop any 33-point .cube in that folder and it
appears everywhere automatically.

NIGHT MODE
----------
Shoot in 5 MP Burst drive (2736x1824 files): stackwatch detects the
burst, waits for it to finish, merges -> <first-frame>_STACK.jpg next
to the burst. 3-30 frames. Singles and 20 MP photos are never touched.
stack.log has timestamps of every detection and merge.

RULES OF ENGAGEMENT (don't break the camera)
---------------------------------------------
- The camera app (di-camera-app-nx300) IS the entire UI. Never kill it.
- NO window manager: if you launch a GUI app it MUST have a Close
  button AND an auto-close timer, or it blocks the whole camera.
  (DISPLAY=:0, ELM_THEME=tizen-hd; see /mnt/mmc/lutpicker for the
  working pattern.)
- nxstack at 5 MP uses ~216 MB RAM (camera has 512 MB) — one burst at
  a time; the daemon already nices it.
- Wi-Fi radio: 2.4 GHz only. wifi.sh owns it; killing it = you must
  rejoin manually (wifi.log has the recipe).
- The SD card is /mnt/mmc. exFAT: no symlinks, no permissions.
- Reboot to re-run autoexec.sh; daemons can be killed/restarted by
  hand otherwise.

VERSION: see the hello app at boot (~12 s, auto-closes at 10 s) or
/mnt/mmc/VERSION. Full docs + sources: github.com/kadalluttu/nx300m-companion
