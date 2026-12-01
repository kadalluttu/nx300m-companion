NX300M SD card package (copy these files to the SD card root)
==============================================================
PACKAGE VERSION: v11 (2026-11-30) - also shown on the hello app at boot
Old cards are easy to spot: the hello screen shows no version line.
v11 = ready-to-edit wifi.conf | v10 = agent manual | v9 = Wi-Fi agent access | v8 = auto night mode | v5+ = photo grading works
(v4 and older have the .JPG-case bug: no *_LUT.jpg siblings appear)

autoexec.sh     - runs at boot (requires MFW firmware or stock 1.10)
inetd.conf      - telnet (port 23, root) + ftpd (port 21)
hello           - EFL demo app (auto-closes after 10s; shows ~12s after boot)
nxlut           - 3D LUT developer: applies .cube LUTs to JPEGs
lutwatch.sh     - daemon: auto-grades each new photo with the active look
lutpicker       - on-camera LUT picker GUI (see below)
picker-launch.sh- trigger daemon for the picker
luts/           - your .cube LUT files

ON-CAMERA LUT PICKER
--------------------
Double-press the TRASH button (within 2 seconds, shooting mode) — a picker
appears on the camera screen: tap a look, it applies instantly (new photos
get it), and the picker closes by itself. "> Name" marks the active look.
Different trigger key: write an xinput keycode to /mnt/mmc/picker-key
(keycodes: see the samsung-nx-hacks wiki, NX300-KeyBindings page).

nxlut usage (via telnet):
  nxlut photo.jpg lut.cube photo_graded.jpg [-q 95]
  nxlut /mnt/mmc/DCIM/100PHOTO lut.cube        (batch: *_LUT.jpg, skip done)

Logs: /mnt/mmc/autoexec.log, /mnt/mmc/lut.log, /mnt/mmc/picker.log
To change the look without the picker: write the full .cube path into
luts/ACTIVE, or set LUT= in lutwatch.sh, or run lutwatch.sh with LUT=... env.

Available LUTs (luts/ directory, approximations from film-stock character):
  velvia          - saturated landscape slide (punchy greens/reds) [default]
  provia          - clean neutral slide
  astia           - soft portrait slide (gentle skin tones)
  classic_chrome  - muted documentary look
  classic_neg     - negative-film character (split tone)
  acros           - B&W with deep blacks
  eterna          - flat cinema look (best for video frames)
  warm_film       - warm fade recipe
Custom looks: drop any .cube (2-129 points, e.g. from Resolve/Filmconvert)
into /mnt/mmc/luts/ — it appears in the picker automatically.

NOTE - custom firmware (nx300m-companion-1.15.bin):
If you flash our custom firmware build, nxlut, nxhello and the 8 LUTs are
ALREADY IN THE CAMERA (/usr/bin, /usr/share/nx300m-companion/). The SD card
package still provides autoexec.sh + the daemons + lutpicker (GUI apps are
not baked into the firmware — keep them on the card).

NXSTACK - multi-frame night mode (automatic)
--------------------------------------------
Shoot in 5MP BURST drive mode (Menu > Drive > Burst): every burst is
detected and merged automatically into  <first-frame>_STACK.jpg next to
the burst (global alignment, ~1-2 min after the burst on-camera).
- bursts of 3..30 frames are stacked; singles/short groups are skipped
- 20MP normal photos are never touched
- logs: /mnt/mmc/stack.log
Manual:  nxstack <dir|files...> -o out.jpg [--mode tripod|global] [--ev -2]
         (--ev -2 brightens an underexposed burst in the merge)
- tripod mode when the camera didn't move (fastest, cleanest)
Validated: 29% noise reduction on handheld 5MP bursts (n=8) vs a single
frame; aligner accurate to ~0.3 px. Stacking uses ~216MB RAM.

WIFI AGENT ACCESS (v9)
----------------------
The camera joins YOUR Wi-Fi at boot, no camera app needed (the stock
firmware has no generic Wi-Fi menu - this script drives the Wi-Fi
stack directly as root). Then telnet to the camera (port 23, root)
for a live shell.

Setup: edit wifi.conf on the card (ships with placeholder values):
  SSID=YourNetworkName     (2.4 GHz networks only!)
  PASS=YourWifiPassword
  PING=172.28.8.132        (host to announce itself to)
Remove wifi.conf to disable. Logs: /mnt/mmc/wifi.log (shows the IP).

IMPORTANT: the network must be the same LAN as the agent machine
(172.28.8.x) for the agent to reach the camera. On boot the camera
pings the PING host so the agent can find it in its ARP table.
