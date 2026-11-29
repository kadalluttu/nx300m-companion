# NX300M Companion — Samsung NX300M Custom Firmware Toolkit

> ### ⚠️ READ FIRST — RISK DISCLAIMER
> Flashing custom firmware can **permanently damage your camera**, void your
> warranty, and destroy data. By downloading or flashing anything from this
> repository **you accept all risks described in
> [DISCLAIMER.md](DISCLAIMER.md)**. If you do not accept these terms, do not
> use this software.

Tools, mods and color-science for the **Samsung NX300M** mirrorless camera
(DRIMeIV, Tizen 1.0-based Linux), built on the
[samsung-nx-hacks](https://github.com/ge0rg/samsung-nx-hacks) knowledge base.

## What's in this repo

### 🎞️ `nxlut/` — in-camera 3D LUT developer
`nxlut` applies industry-standard `.cube` LUTs to JPEG photos **on the camera**
— film simulations, graded looks, instant deliverables with no PC.

```sh
nxlut photo.jpg velvia.cube photo_graded.jpg -q 95   # single photo
nxlut /mnt/mmc/DCIM/100PHOTO velvia.cube             # whole folder
```

- Trilinear interpolation, any 2³–129³ LUT, `DOMAIN_MIN/MAX` support
- 4:4:4 chroma output (graded colors stay exact)
- **Verified pixel-exact**: max deviation 0.26/255 in smooth areas
- ~0.5 s per photo
- `gen_film_luts.py` — generator for film-emulation LUTs:
  **velvia, provia, astia, classic_chrome, classic_neg, acros, eterna**
  (approximations from published film-stock character, not vendor curves)
- Drop in any commercial `.cube` (Resolve, Filmconvert, …) — it just works

### 🖥️ `hello-efl/` — companion GUI app framework
A native EFL (Enlightenment) app that runs **on the camera's own touchscreen**
via `DISPLAY=:0` — buttons, labels, your own UI, without touching the firmware.

```sh
./build.sh hello.c hello   # cross-compiles against the camera's exact libs
```

### 💾 `sdcard-package/` — drop-in SD card contents
- `autoexec.sh` — boot hook: root services + LUT watcher + app launcher
- `lutwatch.sh` — auto-grades every new photo with the active LUT
- `inetd.conf` — telnet (root) + ftpd for remote control
- See `sdcard-package/README.txt` for usage

### 📚 `docs/` — full project documentation
- **[firmware-analysis.md](docs/firmware-analysis.md)** — SLP container format
  (headers, JAMCRC, magic table), verified partition tables, UBI geometry,
  the `autoexec.sh` stub disassembly, forensic MFW diff, GUI architecture
- **[toolchain.md](docs/toolchain.md)** — the complete no-root cross-compile
  environment: cross-gcc setup, Samsung's own dev sysroot, glibc 2.13 CRT,
  qemu headless testing, running the camera's own tools on your PC
- **[flashing.md](docs/flashing.md)** — flashing stock/MFW firmware, sources,
  brick recovery (dnloader mode), post-flash checklist
- **[color-science.md](docs/color-science.md)** — what the IQ framework
  contains (`ipcs_3d_lut` & friends), three customization levels,
  film-LUT recipes with measured results
- **[gui-development.md](docs/gui-development.md)** — four ways to add
  features to the camera GUI, Edje theme decompile/recompile workflow
- **[low-light-stacking.md](docs/low-light-stacking.md)** — phone-style
  multi-frame noise reduction: JPEG vs RAW burst paths (verified specs),
  the tripod loophole, and the NxStack on-camera design
- Render proofs: hello app + LUT contact sheet


## How it works

- **Camera**: Samsung NX300M — DRIMeIV (ARMv7 softfp, NEON), Linux 3.5.0,
  Tizen 1.0, EFL/Edje GUI, X.org
- **Code execution**: flash the community modified firmware (MFW 1.15,
  restores `autoexec.sh` execution + busybox telnetd/ftpd), then everything
  runs from the SD card — **no firmware flashing needed for updates**
- **Toolchain**: cross-compile against Samsung's own OSS release headers/libs
  (`imagedev` sysroot, glibc 2.13) — binaries link only against libraries
  that already exist on the camera
- **Testing**: every binary is smoke-tested under `qemu-arm` with the
  camera's extracted runtime rootfs before it ever touches hardware

## Getting started

1. Flash firmware (one-time):
   **[our custom build](https://github.com/kadalluttu/nx300m-companion/releases/tag/firmware)**
   (MFW base + nxlut + LUTs baked in — recommended) or
   [NX300M-MFW](https://github.com/fritzchentastig/NX300M-MFW/releases)
2. Copy the contents of `sdcard-package/` (plus `nxlut` and `luts/`) to an
   exFAT SD card
3. Boot the camera — telnet in, or just shoot: photos get graded copies
   (~15 s later) with the active LUT

## Related work

- [ge0rg/samsung-nx-hacks](https://github.com/ge0rg/samsung-nx-hacks) — the
  original NX hacking project & wiki
- [fritzchentastig/NX300M-MFW](https://github.com/fritzchentastig/NX300M-MFW) —
  modified NX300M firmware
- [ottokiksmaler/nx500_nx1_modding](https://github.com/ottokiksmaler/nx500_nx1_modding) —
  NX1/NX500 modding (same firmware family)
- [nxfiles.nx.tc](https://nxfiles.nx.tc) — firmware & OSS source archive

## License

MIT — see [LICENSE](LICENSE). LUT files are approximations of film-stock
characteristics and carry no vendor endorsement.
