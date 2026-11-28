# Color Science on the NX300M

What the camera's imaging pipeline actually contains, and three levels of
customization — all findings verified from the extracted rootfs.

## What's inside the IQ framework

`libiq-fw-slpcam.so` (4 MB) exports **3,945 named C++ symbols** and contains a
full LUT-based color pipeline, split into stills (`ipcs_*`) and movie
(`ipcm_*`) paths:

- **`ipcs_3d_lut`** — a genuine 3D LUT stage in the still pipeline
  (`CIpcs3DLutD4` with `m_sR/G/BLut` per-channel tables,
  `CIpcIfInfo::Get3DLut`)
- tone LUT, chroma LUT, edge LUT, YNR (luma noise reduction) LUT
- bayer gamma + **19-point RGB/Y gamma tables**
  (`IQ_AdaptiveTone_GetRGBGammaTable`)
- color-correction and saturation-correction params
- per-unit calibration: AWB adjust, color shading, defect pixel (→ the
  `adj` NAND partition)
- debug dump paths (`/mnt/mmc/dot_dump.dat`, `dpc_lv*_dump.dat`) hint at
  internal state extraction

The tuning data is **compiled into the library** (no external data files),
and the heavy lifting runs on the DRIMe4 DSP cores via IPC.

**Picture Wizard** (Standard, Vivid, Portrait, Landscape, Forest, Retro,
Cool, Calm, Classic + 3 Custom slots) is the user-facing layer —
`T_PWPARAME` structs and `PWset[]` arrays in `libcapture-fw`.

## Three levels of customization

### Level 1 — post-capture 3D LUT developer ✅ done

`nxlut` (this repo): applies `.cube` LUTs to JPEG photos **on the camera**.
See [`nxlut/README.md`](../nxlut/README.md).

### Level 2 — extended Picture Wizard 🟡 needs on-camera experiments

PW parameters are stored via `prefman`; the UI clamps them to ±2 steps.
Open question: does the DSP clamp too? Testable in minutes over telnet:

```sh
# on camera (telnet): find the PW prefman keys
prefman info 1 | grep -i wizard
# push an out-of-range value, shoot, compare
prefman set 1 <offset> l 9
```

If the DSP accepts wider ranges, you get stronger looks than the UI allows.
Easy adjacent win: scripted PW auto-switching (per mode dial, per ISO, …)
from `autoexec.sh`.

### Level 3 — in-pipeline 3D LUT injection 🔴 real RE project

Replace the still pipeline's actual `ipcs_3d_lut` tables inside
`libiq-fw-slpcam.so` → your LUT inside the JPEG engine (and live view).
Mechanically possible — no signing, plain CRC32 firmware format, named
symbols — but requires reversing the table formats + DSP IPC protocol, then
rebuilding a flashable image. Same class of work the
[NX1/NX500 modding](https://github.com/ottokiksmaler/nx500_nx1_modding)
community does on this firmware family.

## Film-simulation LUT recipes

`nxlut/gen_film_luts.py` parameterizes each look. Approximations from
published film-stock character — not vendor curves.

| Look | sat | contrast | lift | shoulder | channel gain | split tone | B&W mix |
|---|---|---|---|---|---|---|---|
| velvia | 1.45 | 0.55 | – | 0.99 | R1.06 G1.03 B0.95 | – | – |
| provia | 1.10 | 0.25 | – | – | – | cool shadows | – |
| astia | 0.92 | 0.18 | 0.02 | 0.985 | R1.02 | warm highlights | – |
| classic_chrome | 0.72 | 0.42 | – | 0.985 | – | cyan shadows | – |
| classic_neg | 0.80 | 0.32 | 0.03 | 0.975 | – | cyan shadows, warm highlights | – |
| acros | 1.00 | 0.55 | – | 0.99 | – | – | (0.33, 0.52, 0.15) |
| eterna | 0.55 | 0.00 | 0.06 | 0.94 | – | subtle cool | – |
| warm_film | 0.88 | ~0.35* | 0.045 | 0.98 | warm midtones | – | – |

\* warm_film uses a full smoothstep S-curve rather than a blend.

Measured results (on a real photo, through the actual ARM binary):

| Look | saturation | luma range | verdict |
|---|---|---|---|
| original | 40.7 | 215.8 | – |
| velvia | 72.3 | 226.0 | punchy, widest color |
| provia | 47.7 | 220.5 | neutral with pop |
| astia | 38.7 | 214.2 | soft portrait |
| classic_chrome | 33.5 | 223.4 | muted documentary |
| classic_neg | 35.4 | 212.7 | negative character |
| acros | **0.0** (mono) | 228.0 | deepest blacks |
| eterna | 20.0 | **190.5** | flattest — cine |

Tune any of these (or add your own looks) in `gen_film_luts.py` and
regenerate.
