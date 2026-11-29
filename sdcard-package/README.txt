NX300M SD card package (copy these files to the SD card root)
==============================================================

autoexec.sh   - runs at boot (requires MFW firmware or stock 1.10)
inetd.conf    - telnet (port 23, root) + ftpd (port 21)
hello         - EFL demo app (shows on camera screen ~12s after boot)
nxlut         - 3D LUT developer: applies .cube LUTs to JPEGs
lutwatch.sh   - daemon: auto-grades each new photo with luts/warm_film.cube
luts/         - your .cube LUT files (edit LUT= in lutwatch.sh to switch)

nxlut usage (via telnet):
  nxlut photo.jpg lut.cube photo_graded.jpg [-q 95]
  nxlut /mnt/mmc/DCIM/100PHOTO lut.cube        (batch: *_LUT.jpg, skip done)

Logs: /mnt/mmc/autoexec.log, /mnt/mmc/lut.log
To change the look: drop any .cube (e.g. from Resolve/Filmconvert) into
/mnt/mmc/luts/ and point LUT= in lutwatch.sh at it.

Available LUTs (luts/ directory, approximations from film-stock character):
  velvia          - saturated landscape slide (punchy greens/reds)
  provia          - clean neutral slide
  astia           - soft portrait slide (gentle skin tones)
  classic_chrome  - muted documentary look
  classic_neg     - negative-film character (split tone)
  acros           - B&W with deep blacks
  eterna          - flat cinema look (best for video frames)
  warm_film       - warm fade recipe
Switch the active look: edit LUT= in lutwatch.sh (default: velvia).

NOTE — custom firmware (nx300m-companion-1.15.bin):
If you flash our custom firmware build, nxlut, nxhello and the 8 LUTs are
ALREADY IN THE CAMERA (/usr/bin, /usr/share/nx300m-companion/). The SD card
then only needs autoexec.sh + inetd.conf + lutwatch.sh (configuration).
