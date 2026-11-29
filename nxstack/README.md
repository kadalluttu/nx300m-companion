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

## Phase 2 (next)

Port to C for the camera: libjpeg decode → fixed-point sRGB↔linear →
phase correlation on grayscale downscale (512 px) + integer-shift accumulate
→ same modes, `NxStack` daemon triggered like the LUT picker.
