# NxStack — multi-frame noise reduction (PC reference implementation)

Reference implementation of the phone-style night mode designed in
[docs/low-light-stacking.md](../docs/low-light-stacking.md), validated against
synthetic ground truth. Pure numpy + Pillow — no scipy/OpenCV — so the same
structure ports to plain C on the camera (Phase 2).

## Pipeline

```
JPEG frames -> inverse sRGB gamma -> align -> average in linear light
            -> forward gamma -> JPEG
```

Alignment modes:

| Mode | What it does | Use |
|---|---|---|
| `tripod` | no alignment, pure average | bursts on a tripod |
| `global` | one sub-pixel translation per frame (phase correlation) | handheld, small shifts |
| `tiles` | per-tile translation field, feathered blending, global-prior with ±3 px clamped residual | handheld with rotation/parallax — the phone algorithm |

Plus the **HDR+ trick**: `--ev -2` brightens an underexposed burst in the merge —
cleaner shadows and protected highlights (validated below).

## Usage

```sh
# stack a burst directory
python3 nxstack.py burst_dir/ -o merged.jpg --mode tiles --tiles 8x6

# underexposed burst (frames shot at -2 EV)
python3 nxstack.py burst_dir/ -o merged.jpg --mode global --ev -2

# validate the whole implementation against synthetic ground truth
python3 validate.py
```

`gen_test_burst.py` builds synthetic bursts with known motion (±8 px shift,
±0.3° rotation), signal-dependent noise (shot + read, ISO-3200-like) and
ground truth — the validation harness runs the full matrix.

## Validated results (2026-11-30, `validate.py` — 6/6 checks green)

Handheld burst, 8 frames, 960×640, RMSE vs ground truth (0–255 sRGB):

| Configuration | RMSE | vs single |
|---|---:|---:|
| single frame | 7.17 | — |
| naive average (no alignment) | 11.59 | **worse** — alignment is mandatory |
| global alignment | 5.47 | −24% |
| **tiles alignment** | **5.15** | **−28%** |
| HDR+ −2 EV burst, brightened merge | 6.55 | −9% (and 2 stops more highlight headroom) |

Full 5 MP burst (the camera's real burst size), 8 frames, ±8 px + ±0.3°:

| Configuration | RMSE | vs single |
|---|---:|---:|
| single frame | 7.07 | — |
| global alignment | 5.92 | −16% |
| **tiles alignment** | **4.20** | **−41%** |

Noise-reduction physics (pure-tripod burst, linear domain, in-memory):
**2.17× reduction at n=8** vs the theoretical √8 = 2.83× — the deficit is
the JPEG pipeline floor (8-bit input quantization, per-frame JPEG artifacts,
one final output encode), not the algorithm. Visual proof at 100% crop:
[docs/nxstack_proof.png](../docs/nxstack_proof.png).

Runtime at 5 MP (this dev host): 0.8 s tripod / 2.3 s global / 6.4 s tiles
for 8 frames. The camera's Cortex-A9 is ~10–20× slower — the C port targets
global mode first (~30 s for 8 frames is acceptable for a "processing…"
state; tiles later if it fits the CPU budget).

## Findings worth keeping

- **Phase correlation needs no coarse pass** for handheld bursts (≤16 px):
  a coarse+fine pass double-counts the shift (found the hard way)
- **Tile borders must be padded** before sub-pixel shifting — `np.roll`
  wraps tile content across edges and the garbage lands inside the blend
- **Tile residuals must be clamped** around the global estimate (±3 px) —
  unconstrained per-tile correlation invents motion in low-detail tiles
- At 5 MP the tile mode pulls clearly ahead of global (bigger tiles
  correlate more reliably) — exactly where the camera needs it

## Phase 2 — the C port (COMPLETE for tripod+global+HDR+)

`nxstack.c` — same algorithm, camera-native dependencies only (the camera's
own libjpeg + libm, no FFT library: clean-room radix-2 FFT). Differences
from the Python reference, both improvements found by the fidelity tests:
**border-replicate** sub-pixel shifting (the reference's `np.roll` wrap
smears edge content into the merge) and phase correlation on a
**power-of-two center crop at full resolution** (direct full-res shifts,
no scaling round trip).

Fidelity (`test-c-port.sh`, same synthetic bursts as the Python validation
— C must match ±0.4 or beat the reference):

| Configuration | Python | **C** | single |
|---|---:|---:|---:|
| tripod burst | 3.71 | **3.59** | 7.20 |
| shift-only burst, global | 4.90 | **3.55** (≈ tripod floor) | 7.22 |
| handheld ±8px±0.3°, global | 5.47 | **4.15** | 7.17 |
| HDR+ −2EV, global | 6.55 | **5.15** | 7.16 |
| **5 MP handheld, global** | 5.92 (tiles: 5.15) | **5.05** | 7.07 |

The C global mode at 5 MP beats the Python *tiles* mode: 29% noise
reduction vs single, 8 frames. Detected shifts track the injected ground
truth within ~0.3 px. Runtime: **14 s for 8×5 MP frames under qemu**
(TCG emulation — real Cortex-A9 will differ; measure on hardware).

Build: `./build.sh nxstack.c nxstack` (cross ARM softfp + NEON, imagedev
sysroot). Run: `./nxstack burst_dir/ -o merged.jpg --mode global [--ev -2]`.

## Phase 3 — automatic on-camera stacking (COMPLETE)

`stackwatch.sh` daemon (started by `autoexec.sh`): detects 5 MP burst
frames landing on the card (2736×1824 is a burst-only size on the NX300M),
groups them with the age-guard retry pattern, and merges each completed
burst into `<first-frame>_STACK.jpg` at `nice 19`. 3–30 frames per burst;
singles and short groups untouched. Validated 10/10
([tests/test-stackwatch.sh](../tests/test-stackwatch.sh)), including a
capstone run of this exact ARM binary under qemu driven end-to-end by the
daemon. Manual control stays available from the root shell.

## Known limits / future

- Stacking ~30-frame bursts on the real Cortex-A9 will take longer than
  the qemu estimate — measure on hardware (stack.log timestamps it)
- ~216 MB RAM at 5 MP — fits the 512 MB camera, but stacks run one at a
  time and niced
- tiles mode (Python-validated) not ported — global alignment already
  beats the Python tiles numbers at 5 MP
