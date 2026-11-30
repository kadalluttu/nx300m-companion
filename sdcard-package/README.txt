NX300M SD card package (copy these files to the SD card root)
==============================================================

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

NXSTACK - multi-frame night mode (new, manual for now)
------------------------------------------------------
Stacks a burst of JPEGs into one low-noise photo (phone night mode):
aligns frames (phase correlation), averages in linear light.

Manual use via telnet (stack ONLY the burst frames - copy them aside first):
  mkdir /tmp/burst
  cp /mnt/mmc/DCIM/100PHOTO/SAM_001{0..7}.JPG /tmp/burst/
  nxstack /tmp/burst -o /mnt/mmc/SAM_0010_STACK.jpg --mode global

Options: --mode tripod|global  --ev -2 (brighten underexposed bursts)
- use tripod mode when the camera didn't move (fastest, cleanest)
- Phase 3 (automatic burst detection + stacking) is in development.

Validated: 29% noise reduction on handheld 5MP bursts (n=8) vs a single
frame; aligner accurate to ~0.3 px. ~216MB RAM at 5MP.
