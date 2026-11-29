#!/usr/bin/env python3
"""Generate a synthetic NX300M 5MP burst with ground truth, for validating
the NxStack reference: a detail-rich test scene, signal-dependent noise,
random handheld motion (shift + small rotation), optional underexposure.

Outputs into a directory:
  clean.npy    float32 linear ground truth
  clean.png    sRGB view of the clean scene
  f_0000.jpg.. JPEG burst frames (the camera's real output format)
  meta.json    N, shifts, rotations, EV — for verifying the aligner
"""
import argparse
import json
import os

import numpy as np
from PIL import Image


def srgb_to_linear(c):
    c = np.asarray(c, dtype=np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def test_scene(w, h, rng):
    """Detail-rich synthetic scene: gradients, patches, edges, texture."""
    x = np.linspace(0, 1, w, dtype=np.float32)
    y = np.linspace(0, 1, h, dtype=np.float32)
    X, Y = np.meshgrid(x, y)

    lin = np.zeros((h, w, 3), dtype=np.float32)
    # smooth base gradient (dark-ish, low-light scene)
    lin[..., 0] = 0.02 + 0.30 * X
    lin[..., 1] = 0.02 + 0.25 * Y
    lin[..., 2] = 0.03 + 0.20 * (1 - X)

    # colored patch grid (24-patch style)
    ph, pw = h // 8, w // 12
    for i in range(8):
        for j in range(12):
            if (i + j) % 3 == 0:
                c = np.array([rng.uniform(0.05, 0.9) for _ in range(3)],
                             dtype=np.float32)
                lin[i*ph + ph//8:i*ph + ph - ph//8,
                    j*pw + pw//8:j*pw + pw - pw//8] = c * 0.7

    # sharp black/white edges (checkerboard corner zone)
    z = lin[3*h//8:3*h//8 + h//4, 3*w//8:3*w//8 + w//4]
    yy, xx = np.mgrid[0:z.shape[0], 0:z.shape[1]]
    mask = ((xx // 16 + yy // 16) % 2).astype(np.float32)[..., None]
    lin[3*h//8:3*h//8 + h//4, 3*w//8:3*w//8 + w//4] = \
        mask * z + (1 - mask) * (0.5 + 0.4 * z)

    # fine texture everywhere (for alignment): low-amplitude blue noise
    tex = rng.uniform(-1, 1, (h // 3, w // 3, 1)).astype(np.float32)
    tex = np.asarray(Image.fromarray(
        ((tex - tex.min()) / (tex.ptp() + 1e-6) * 255).astype(np.uint8)
        [:, :, 0] if tex.ndim == 3 else tex).resize(
        (w, h), Image.Resampling.BILINEAR),
        dtype=np.float32) / 255.0 - 0.5
    lin += tex[..., None] * 0.05

    # vignette (realistic lens falloff)
    r = np.sqrt((X - 0.5) ** 2 + (Y - 0.5) ** 2) / 0.7071
    lin *= np.clip(1.0 - 0.35 * r ** 2, 0, 1)[..., None]

    return np.clip(lin, 0, 1)


def warp(img, dy, dx, rot_deg):
    """Inverse-map affine warp (translation + rotation about center), bilinear."""
    h, w = img.shape[:2]
    th = np.deg2rad(rot_deg)
    c, s = np.cos(th), np.sin(th)
    cy, cx = h / 2, w / 2
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    # inverse mapping: output pixel -> source coords
    xr = (xs - cx - dx) * c + (ys - cy - dy) * s + cx
    yr = -(xs - cx - dx) * s + (ys - cy - dy) * c + cy
    x0 = np.floor(xr).astype(np.int32); y0 = np.floor(yr).astype(np.int32)
    fx = (xr - x0)[..., None]; fy = (yr - y0)[..., None]
    out = np.zeros_like(img)
    for yy, xx, wgt in ((y0, x0, (1-fy)*(1-fx)), (y0, x0+1, (1-fy)*fx),
                        (y0+1, x0, fy*(1-fx)), (y0+1, x0+1, fy*fx)):
        m = (yy >= 0) & (yy < h) & (xx >= 0) & (xx < w)
        valid = m[..., None] & (wgt > 0)
        cl_y = np.clip(yy, 0, h - 1); cl_x = np.clip(xx, 0, w - 1)
        out += np.where(valid, img[cl_y, cl_x] * wgt, 0).astype(np.float32)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("outdir")
    ap.add_argument("-n", type=int, default=8, help="frame count")
    ap.add_argument("--width", type=int, default=960)
    ap.add_argument("--height", type=int, default=640)
    ap.add_argument("--ev", type=float, default=0.0,
                    help="underexpose frames by this many stops")
    ap.add_argument("--max-shift", type=float, default=8.0, help="px")
    ap.add_argument("--max-rot", type=float, default=0.3, help="degrees")
    ap.add_argument("--seed", type=int, default=42)
    args = ap.parse_args()

    rng = np.random.default_rng(args.seed)
    os.makedirs(args.outdir, exist_ok=True)

    clean = test_scene(args.width, args.height, rng)
    np.save(os.path.join(args.outdir, "clean.npy"), clean)
    Image.fromarray((linear_to_srgb(clean) * 255 + 0.5).astype(np.uint8)).save(
        os.path.join(args.outdir, "clean.png"))

    # noise model: sigma = sqrt(a*I + b) in linear — shot + read noise,
    # tuned so a mid-gray frame looks like ISO 3200 on a 2013 APS-C sensor
    a, b = 0.004, 2e-5
    meta = {"n": args.n, "ev": args.ev, "shifts": [], "rots": [], "a": a, "b": b}

    for i in range(args.n):
        dy = float(rng.uniform(-args.max_shift, args.max_shift))
        dx = float(rng.uniform(-args.max_shift, args.max_shift))
        rot = float(rng.uniform(-args.max_rot, args.max_rot)) if i else 0.0
        if i == 0:
            dy = dx = 0.0
        moved = warp(clean, dy, dx, rot)
        sigma = np.sqrt(a * moved + b)
        noisy = moved + rng.normal(0, 1, moved.shape).astype(np.float32) * sigma
        # exposure: -2 EV means the sensor got 1/4 the light -> darken.
        # (2**ev with ev<1 darkens; the MERGE brightens back with 2**-ev.)
        noisy = np.clip(noisy * (2.0 ** args.ev), 0, 1)
        srgb = (linear_to_srgb(noisy) * 255 + 0.5).astype(np.uint8)
        Image.fromarray(srgb).save(os.path.join(args.outdir, f"f_{i:04d}.jpg"),
                                   quality=92)
        meta["shifts"].append([dy, dx])
        meta["rots"].append(rot)

    with open(os.path.join(args.outdir, "meta.json"), "w") as f:
        json.dump(meta, f, indent=1)
    print(f"burst: {args.n} frames {args.width}x{args.height} ev={args.ev} -> {args.outdir}")


if __name__ == "__main__":
    main()
