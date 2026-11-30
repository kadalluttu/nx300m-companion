# Multi-frame low-light stacking (phone-style night mode)

Phones cut noise by capturing a burst of frames, aligning them, and averaging —
noise drops by **√N**. The NX300M never shipped this, but the camera has the
raw ingredients and this project controls the firmware, so it is buildable.

| Frames averaged | Noise reduction | Effective gain |
|---|---|---|
| 4 | ÷2 | +1 stop |
| 9 | ÷3 | +1.6 stops |
| 30 | ÷5.5 | +2.4 stops |

## Capture paths (verified specs)

| | RAW (SRW v2) | JPEG |
|---|---|---|
| Depth | **12-bit linear**, lossless delta compression (~22 MB/frame) | 8-bit gamma, 4:2:0 chroma |
| Frames per press | **5–6** @ 7.1 fps | **13–14 @ 8.6 fps (20 MP)** or **30 @ 10–30 fps (5 MP burst)** |
| Stacking ceiling | +1.2 stops | +2.4 stops on paper |
| Baked-in processing | none — pre-demosaic, no NR | Samsung high-ISO NR + sharpening |
| Merge where | PC easily; on-camera borderline | on-camera feasible (~75–90 MB working set) |

Sources: Samsung spec sheet, imaging-resource burst testing, SRW format analysis
(12-bit confirmed by file sizes and format tables; 14-bit only arrived with NX500/NX1).
Burst (5 MP) mode records JPEG only.

## JPEG vs RAW — what actually matters

- **RAW wins per frame**: 12-bit linear data averages pristine Gaussian noise;
  merging *before* demosaic (average Bayer samples per CFA position) avoids
  compounding interpolation noise; no baked NR.
- **JPEG wins on frame count**: 30 frames beat 6. But Samsung's baked-in NR is
  the real ceiling — denoised/sharpened noise is correlated between frames, so
  it averages out less cleanly. Realistic JPEG-30 gain: **+1.5–2 stops**, not
  the theoretical +2.4.
- **Tripod loophole**: nothing moves between frames, so merge across presses —
  4–6 RAW presses × 5 frames = 20–30 RAW frames → **+2 to +2.4 stops at
  12-bit quality, full 20 MP**. Best image the camera can produce in low light.

## Recommendations

| Scenario | Path | Gain |
|---|---|---|
| Handheld, shoot-and-go | 5 MP × 30 JPEG burst → on-camera stacker | +1.5–2 stops |
| Handheld, max quality, PC | RAW 6-frame burst → darktable merge | +1.2 clean stops |
| Tripod / astro / static | repeated RAW presses, merge all on PC | +2 to +2.4 stops |

PC tools that work today with NX300M output: darktable (RAW merge),
Hugin `align_image_stack`, Sequator (Windows, handheld night).

## NxStack — on-camera design (Phase 1+2 complete)

**Phase 1 complete** — the PC reference implementation is validated
([nxstack/](../nxstack/)): 6/6 checks green, 41% noise reduction at 5 MP with
tile alignment (8-frame handheld burst, ±8 px + ±0.3°), 2.17× in-memory
reduction vs the 2.83× theoretical bound (deficit = JPEG pipeline floor).

**Phase 2 complete** — the C port ([nxstack/nxstack.c](../nxstack/nxstack.c),
commit `5d43ed0`) runs on the camera with zero new dependencies: fidelity
4/4 vs the reference and it beats it (border-replicate shifting + full-res
center-crop correlation): 5 MP global 5.05 vs Python tiles 5.15;
handheld 4.15 vs 5.47; shift-only at the tripod floor; 14 s for 8×5 MP
frames under qemu.

**Phase 3 complete** — automatic stacking: the `stackwatch` daemon detects
5 MP bursts on the card and merges each into `<first-frame>_STACK.jpg`
(10/10 validated in [tests/test-stackwatch.sh](../tests/test-stackwatch.sh),
including the real ARM binary end-to-end under qemu).

1. **Path**: 5 MP × 30 JPEG burst — the only mode with enough frames that fits
   camera RAM/CPU
2. **Merge in linear light**: inverse-gamma each JPEG → float accumulate →
   re-encode (better than gamma-domain averaging, nearly free)
3. **RAM working set** (~75–90 MB): 2736×1824×3×4 B float accumulator (60 MB)
   + one decoded frame (15 MB), streaming decode-and-add
4. **Set in-camera Sharpness to minimum** for burst shooting — reduces the
   sharpening correlation that fights the average
5. **HDR+ trick**: underexpose each frame 1–2 stops (faster shutter), brighten
   in the merge — cleaner shadows and protected highlights; 30 frames at −2 EV
   ≈ a single shot two ISO stops lower, minus read noise
6. Alignment stages: tripod (pure average) → global transform → local tiles

Not possible: ISP-level capture (the DRIMe IV pipeline is closed — stacking is
always post-capture from saved files), RAW in 5 MP burst mode.
