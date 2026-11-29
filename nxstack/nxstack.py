#!/usr/bin/env python3
"""NxStack — multi-frame noise-reduction reference implementation (PC).

Implements the phone-style night-mode algorithm designed in
docs/low-light-stacking.md for the NX300M:

  decode JPEGs -> inverse sRGB gamma -> align -> average in linear light
  -> forward gamma -> encode

Alignment modes:
  tripod  no alignment (pure average; frames assumed identical geometry)
  global  one translation per frame, sub-pixel, via phase correlation
  tiles   per-tile translation field (parallax / small rotation), with
          feathered overlap blending

Also supports the HDR+ trick: underexposed bursts brightened in the merge
(--ev). Pure numpy — no scipy/OpenCV dependency, so the same structure
ports to plain C on the camera.

Usage:
  nxstack.py burst_dir/ -o merged.jpg [--mode global] [--tiles 8x6]
              [--ev -2] [--quality 95]
"""
import argparse
import json
import os
import sys

import numpy as np
from PIL import Image

# ---------- color ----------

def srgb_to_linear(c):
    c = np.asarray(c, dtype=np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


# ---------- geometry ----------

def shift_bilinear(img, dy, dx):
    """Sub-pixel translate by combining four integer rolls (bilinear)."""
    yi, xi = int(np.floor(dy)), int(np.floor(dx))
    fy, fx = dy - yi, dx - xi
    a = np.roll(img, (yi, xi), axis=(0, 1))
    b = np.roll(img, (yi, xi + 1), axis=(0, 1))
    c = np.roll(img, (yi + 1, xi), axis=(0, 1))
    d = np.roll(img, (yi + 1, xi + 1), axis=(0, 1))
    return (1 - fy) * ((1 - fx) * a + fx * b) + fy * ((1 - fx) * c + fx * d)


def phase_correlation(ref, mov, upscale=1):
    """Return (dy, dx) that aligns mov to ref, sub-pixel via parabola fit."""
    R = np.fft.rfft2(ref)
    M = np.fft.rfft2(mov)
    cross = R * np.conj(M)
    cross /= np.maximum(np.abs(cross), 1e-12)
    corr = np.fft.irfft2(cross, s=ref.shape)
    peak = np.unravel_index(np.argmax(corr), corr.shape)
    h, w = corr.shape

    def wrap(i, n):
        return i if i < n // 2 else i - n

    y0, x0 = wrap(peak[0], h), wrap(peak[1], w)

    # parabolic sub-pixel around the peak (both axes)
    def sub(i, n, lo, mid, hi):
        den = lo - 2 * mid + hi
        off = 0.5 * (lo - hi) / den if abs(den) > 1e-12 else 0.0
        off = np.clip(off, -0.5, 0.5)
        j = i + 1 if i + 1 < n // 2 else i - 1  # safe neighbor
        return off

    # neighbors with wraparound handling
    def val(y, x):
        return corr[y % h, x % w]

    dy_sub = 0.5 * (val(peak[0] - 1, peak[1]) - val(peak[0] + 1, peak[1])) / max(
        abs(val(peak[0] - 1, peak[1]) - 2 * val(peak[0], peak[1]) + val(peak[0] + 1, peak[1])), 1e-12)
    dx_sub = 0.5 * (val(peak[0], peak[1] - 1) - val(peak[0], peak[1] + 1)) / max(
        abs(val(peak[0], peak[1] - 1) - 2 * val(peak[0], peak[1]) + val(peak[0], peak[1] + 1)), 1e-12)
    dy_sub = float(np.clip(dy_sub, -0.5, 0.5))
    dx_sub = float(np.clip(dx_sub, -0.5, 0.5))
    return y0 + dy_sub, x0 + dx_sub


def gray(lin):
    return lin[..., 0] * 0.2126 + lin[..., 1] * 0.7152 + lin[..., 2] * 0.0722


# ---------- stacker ----------

def load_linear(path):
    img = np.asarray(Image.open(path).convert("RGB"), dtype=np.float32) / 255.0
    return srgb_to_linear(img)


def align_estimate(ref_g, mov_g):
    """Global translation between two grayscale arrays (sub-pixel).
    Handheld burst shifts are small (<= ~16 px); a single full-resolution
    phase correlation finds them precisely — no coarse pass (a coarse+fine
    pass would double-count the shift)."""
    return phase_correlation(ref_g, mov_g)


def stack(paths, mode="global", tiles=(8, 6), ev=0.0, quality=95,
          out_path="merged.jpg", verbose=True):
    n = len(paths)
    if n == 0:
        raise SystemExit("no input frames")

    ref = load_linear(paths[0])
    H, W = ref.shape[:2]
    ref_g = gray(ref)

    acc = np.zeros_like(ref)
    weight = np.zeros((H, W), dtype=np.float32)

    # tile geometry (only used in tiles mode)
    th = tw = 0
    ys = xs = []
    if mode == "tiles":
        ty, tx = tiles
        th, tw = (H + ty - 1) // ty, (W + tx - 1) // tx
        oy, ox = th // 2, tw // 2   # 50% overlap
        ys = list(range(0, max(H - th, 0) + 1, oy)) or [0]
        xs = list(range(0, max(W - tw, 0) + 1, ox)) or [0]
        if ys[-1] + th < H: ys.append(H - th)
        if xs[-1] + tw < W: xs.append(W - tw)

    for idx, p in enumerate(paths):
        frame = ref if idx == 0 else load_linear(p)
        if ev != 0.0:
            frame = frame * (2.0 ** -ev)   # brighten underexposed bursts
        fg = gray(frame)

        if mode == "tripod" or idx == 0:
            acc += frame
            weight += 1.0
            continue

        if mode == "global":
            dy, dx = align_estimate(ref_g, fg)
            if verbose:
                print(f"  frame {idx}: shift {dy:+.2f},{dx:+.2f}")
            acc += shift_bilinear(frame, dy, dx)
            weight += 1.0
        elif mode == "tiles":
            g_dy, g_dx = align_estimate(ref_g, fg)
            PAD = 24
            for y0 in ys:
                for x0 in xs:
                    rt = ref_g[y0:y0 + th, x0:x0 + tw]
                    mt = fg[y0:y0 + th, x0:x0 + tw]
                    dy, dx = g_dy, g_dx
                    if rt.std() >= 0.01:
                        t_dy, t_dx = phase_correlation(rt, mt)
                        # residual around the global shift, tightly clamped:
                        # tiles refine parallax/rotation, they must not invent
                        # large independent motion
                        r_dy = float(np.clip(t_dy - g_dy, -3.0, 3.0))
                        r_dx = float(np.clip(t_dx - g_dx, -3.0, 3.0))
                        dy, dx = g_dy + r_dy, g_dx + r_dx
                    # feather mask for this tile
                    m = np.ones((th, tw), dtype=np.float32)
                    f = 8
                    for e in range(f):
                        m[e, :] *= (e + 1) / f
                        m[-e - 1, :] *= (e + 1) / f
                        m[:, e] *= (e + 1) / f
                        m[:, -e - 1] *= (e + 1) / f
                    # shift a PADDED tile so roll-wrap garbage stays outside
                    # the visible tile, then crop
                    py0, px0 = max(0, y0 - PAD), max(0, x0 - PAD)
                    py1, px1 = min(H, y0 + th + PAD), min(W, x0 + tw + PAD)
                    padded = frame[py0:py1, px0:px1]
                    shifted_full = shift_bilinear(padded, dy, dx)
                    oy, ox = y0 - py0, x0 - px0
                    shifted = shifted_full[oy:oy + th, ox:ox + tw]
                    acc[y0:y0 + th, x0:x0 + tw] += shifted * m[..., None]
                    weight[y0:y0 + th, x0:x0 + tw] += m

    merged = acc / np.maximum(weight[..., None], 1e-6)
    out = (linear_to_srgb(merged) * 255.0 + 0.5).astype(np.uint8)
    Image.fromarray(out).save(out_path, quality=quality)
    if verbose:
        print(f"merged {n} frames [{mode}] -> {out_path}")
    return out_path


def main():
    ap = argparse.ArgumentParser(description="NxStack reference stacker")
    ap.add_argument("inputs", nargs="+", help="frame JPEGs (or a directory)")
    ap.add_argument("-o", "--out", default="merged.jpg")
    ap.add_argument("--mode", choices=["tripod", "global", "tiles"], default="global")
    ap.add_argument("--tiles", default="8x6", help="tile grid, e.g. 8x6")
    ap.add_argument("--ev", type=float, default=0.0,
                    help="exposure compensation of the burst (e.g. -2 to brighten)")
    ap.add_argument("--quality", type=int, default=95)
    args = ap.parse_args()

    paths = []
    for i in args.inputs:
        if os.path.isdir(i):
            paths += sorted(os.path.join(i, f) for f in os.listdir(i)
                            if f.lower().endswith((".jpg", ".jpeg")))
        else:
            paths.append(i)
    ty, tx = (int(x) for x in args.tiles.split("x"))
    stack(paths, mode=args.mode, tiles=(ty, tx), ev=args.ev,
         quality=args.quality, out_path=args.out)


if __name__ == "__main__":
    main()
