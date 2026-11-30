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

## 🚀 Quick start

Two one-time pieces, then it's fully automatic:

> **The firmware enables code execution. The SD package is the workflow.**
> The flash alone doesn't start anything — `autoexec.sh` on the SD card is
> what activates the LUT watcher, the root shell and the demo app at boot.

### 1️⃣ Flash the firmware (one-time, ~5 min)

- Download **[nx300m-companion-1.15.bin](https://github.com/kadalluttu/nx300m-companion/releases/tag/firmware)**
  (our custom build: MFW base with `nxlut` + the 8 film LUTs baked in) — or
  [NX300M-MFW](https://github.com/fritzchentastig/NX300M-MFW/releases)
- **Rename it to `nx300m.bin`**, copy to the root of an **exFAT** SD card
- Camera: Menu → Settings → Device Information → Firmware Update →
  Body Firmware Update — never power off during the update
- Full guide, pre-flight checklist and brick recovery:
  **[docs/flashing.md](docs/flashing.md)**

### 2️⃣ Copy the SD package to the card (one-time, 1 min)

Download **[sdcard-package.zip](https://github.com/kadalluttu/nx300m-companion/releases/download/firmware/sdcard-package.zip)**
and extract it **straight to the SD card root** (or copy the files from
[`sdcard-package/`](sdcard-package/) manually):

```
autoexec.sh    boot hook: starts everything below
inetd.conf     telnet (:23) + ftp (:21) services
lutwatch.sh    the auto-grading daemon
picker-launch.sh + lutpicker   on-camera LUT picker (double-press TRASH)
luts/          the 8 film .cube looks (velvia, provia, astia, …)
nxlut          LUT developer binary   ┐ optional with our custom
hello          demo GUI app binary    ┘ firmware (baked in) —
               required on stock+MFW
```

### 3️⃣ Shoot — grading is automatic

Take photos normally. Within ~15 s each new JPEG gets a graded sibling:

```
DCIM/100PHOTO/SAM_0001.jpg        ← your original, never modified
DCIM/100PHOTO/SAM_0001_LUT.jpg    ← graded with the active look
```

**How you know it's working:**
- The hello demo app appears on the camera screen ~12 s after boot
- `autoexec.log` and `lut.log` appear on the SD card
- The camera still reports firmware "1.15" (by design — safe identity)

## 🎞️ Day-to-day usage

| Task | How |
|---|---|
| **Switch the active look** | **Double-press the TRASH button** (shooting mode) → on-camera picker → tap a look. Or edit `luts/ACTIVE` on the card. Default: `velvia`. |
| **Use your own LUTs** | Drop any `.cube` (Resolve, Filmconvert, …) into `luts/` — it appears in the picker automatically |
| **Root shell** | Connect the camera to Wi-Fi, then `telnet <camera-ip>` (port 23, root, no password) |
| **Grade manually** | `nxlut photo.jpg luts/acros.cube out.jpg` or `nxlut <folder> luts/acros.cube` (batch) via telnet |
| **File access** | FTP on port 21, or pull the SD card |

The 8 bundled looks: **velvia** (default, punchy slide), **provia** (neutral),
**astia** (soft portrait), **classic_chrome** (documentary),
**classic_neg** (negative character), **acros** (B&W), **eterna** (flat
cinema), **warm_film** (warm fade).

## What's in this repo

### 🎞️ `nxlut/` — in-camera 3D LUT developer
`nxlut` applies industry-standard `.cube` LUTs to JPEG photos **on the camera**
— film simulations, graded looks, instant deliverables with no PC.

- Trilinear interpolation, any 2³–129³ LUT, `DOMAIN_MIN/MAX` support
- 4:4:4 chroma output (graded colors stay exact)
- **Verified pixel-exact**: max deviation 0.26/255 in smooth areas
- ~0.5 s per photo; `gen_film_luts.py` generates the bundled film looks
- Source + docs: [`nxlut/README.md`](nxlut/README.md)

### 🖥️ `hello-efl/` — companion GUI app framework
A native EFL (Enlightenment) app that runs **on the camera's own touchscreen**
via `DISPLAY=:0` — buttons, labels, your own UI, without touching the firmware.
Cross-compiles against Samsung's own OSS libs: [`hello-efl/README.md`](hello-efl/README.md)

### 💾 `sdcard-package/` — the runtime workflow
Everything that makes the camera *do* things at boot (see Quick start step 2).
Full usage notes: [`sdcard-package/README.txt`](sdcard-package/README.txt)

### 🌙 `nxstack/` — multi-frame night mode (automatic)
Phone-style burst stacking for low light: phase-correlation alignment,
linear-light merging, the HDR+ underexposure trick. **Shoot a 5 MP BURST
and it's merged automatically** into `<first-frame>_STACK.jpg — 29% noise
reduction on handheld 5 MP bursts (n=8), aligner accurate to ~0.3 px,
camera-native C (its own libjpeg + clean-room FFT). Fully automatic via
the `stackwatch` daemon; manual control from the root shell too.
Details: [nxstack/README.md](nxstack/README.md)

### 📚 `docs/` — full project documentation
- **[firmware-analysis.md](docs/firmware-analysis.md)** — SLP container format
  (headers, JAMCRC, magic table), verified partition tables, UBI geometry,
  the `autoexec.sh` stub disassembly, forensic MFW diff, GUI architecture
- **[toolchain.md](docs/toolchain.md)** — the complete no-root cross-compile
  environment: cross-gcc setup, Samsung's own dev sysroot, glibc 2.13 CRT,
  qemu headless testing, running the camera's own tools on your PC
- **[flashing.md](docs/flashing.md)** — flashing stock/MFW/custom firmware,
  sources, brick recovery (dnloader mode), post-flash checklist
- **[color-science.md](docs/color-science.md)** — what the IQ framework
  contains (`ipcs_3d_lut` & friends), three customization levels,
  film-LUT recipes with measured results
- **[gui-development.md](docs/gui-development.md)** — four ways to add
  features to the camera GUI, Edje theme decompile/recompile workflow
- **[low-light-stacking.md](docs/low-light-stacking.md)** — phone-style
  multi-frame noise reduction: JPEG vs RAW burst paths (verified specs),
  the tripod loophole, and the NxStack on-camera design
- Render proofs: hello app + LUT contact sheet

### 🧪 `tests/` — the validation suite
Four scripts, ~30 checks, all runnable without a camera (the binary
tests use the qemu emulation setup from
[toolchain.md](docs/toolchain.md)):

- `test-lutwatch.sh` — the auto-grading daemon end-to-end (extension
  cases, the age-guard retry race, idempotency, ACTIVE switching)
- `test-picker-launch.sh` — the TRASH double-press trigger parsing
- `test-picker-nxlut-package.sh` — picker matrix, all 8 LUTs on a real
  JPEG, package integrity
- `test-stackwatch.sh` — auto night mode: burst grouping, young-file
  retry, and a capstone run of the real ARM binary under qemu

Details: [tests/README.md](tests/README.md). Every package release is
validated here before shipping — these suites caught 6 real bugs
pre-release.

## How it works

- **Camera**: Samsung NX300M — DRIMeIV (ARMv7 softfp, NEON), Linux 3.5.0,
  Tizen 1.0, EFL/Edje GUI, X.org
- **Code execution**: the modified firmware (MFW) restores `autoexec.sh`
  execution + busybox telnetd/ftpd; everything else runs from the SD card —
  **no firmware re-flashing needed for updates**
- **Toolchain**: cross-compile against Samsung's own OSS release headers/libs
  (`imagedev` sysroot, glibc 2.13) — binaries link only against libraries
  that already exist on the camera
- **Testing**: every binary is smoke-tested under `qemu-arm` with the
  camera's extracted runtime rootfs before it ever touches hardware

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
