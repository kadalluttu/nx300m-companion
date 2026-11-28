#!/usr/bin/env python3
"""
Film-emulation LUT generator for nxlut (NX300M).
Generates .cube files approximating classic film stock characters.
These are approximations from published emulsion characteristics,
not extracted from any camera.
"""
import os

SIZE = 33
OUT = os.path.expanduser("~/nx300m-firmware/nxlut")


def smoothstep(x):
    return x * x * (3 - 2 * x)


def clamp01(v):
    return 0.0 if v < 0 else (1.0 if v > 1 else v)


def make_look(sat=1.0, contrast=0.0, lift=0.0, shoulder=1.0,
              shadow_tint=(0.0, 0.0, 0.0), highlight_tint=(0.0, 0.0, 0.0),
              channel_gain=(1.0, 1.0, 1.0), bw_mix=None, strength=1.0):
    """sat: saturation multiplier; contrast: 0..1 blend toward smoothstep;
    lift/shoulder: black lift / white shoulder; tints: RGB added weighted by
    shadow/highlight luma; channel_gain: per-channel multiplier; bw_mix:
    (r,g,b) luminance weights for B&W; strength: overall mix with original."""

    def look(r, g, b):
        r0, g0, b0 = r, g, b
        luma = 0.299 * r + 0.587 * g + 0.114 * b

        if bw_mix:
            y = bw_mix[0] * r + bw_mix[1] * g + bw_mix[2] * b
            r = g = b = y
            luma = y

        # saturation
        r = luma + (r - luma) * sat
        g = luma + (g - luma) * sat
        b = luma + (b - luma) * sat

        # per-channel gain
        r *= channel_gain[0]
        g *= channel_gain[1]
        b *= channel_gain[2]

        # tone: lift -> S-contrast -> shoulder
        def tone(c):
            c = lift + (shoulder - lift) * c
            c = c + (smoothstep(clamp01(c)) - c) * contrast
            return c
        r, g, b = tone(r), tone(g), tone(b)

        # split toning (subtle)
        sl = smoothstep(luma)
        r += shadow_tint[0] * (1 - sl) + highlight_tint[0] * sl
        g += shadow_tint[1] * (1 - sl) + highlight_tint[1] * sl
        b += shadow_tint[2] * (1 - sl) + highlight_tint[2] * sl

        # strength blend
        r = r0 + (r - r0) * strength
        g = g0 + (g - g0) * strength
        b = b0 + (b - b0) * strength

        return (clamp01(r), clamp01(g), clamp01(b))

    return look


LOOKS = {
    # Ultra-saturated landscape slide film
    "velvia": make_look(
        sat=1.45, contrast=0.55, shoulder=0.99,
        channel_gain=(1.06, 1.03, 0.95)),
    # Clean neutral slide film
    "provia": make_look(
        sat=1.10, contrast=0.25,
        shadow_tint=(0.0, 0.005, 0.008)),
    # Soft portrait slide film
    "astia": make_look(
        sat=0.92, contrast=0.18, lift=0.02, shoulder=0.985,
        channel_gain=(1.02, 1.0, 0.99),
        highlight_tint=(0.012, 0.006, 0.0)),
    # Muted documentary look
    "classic_chrome": make_look(
        sat=0.72, contrast=0.42, shoulder=0.985,
        shadow_tint=(0.0, 0.008, 0.014),
        highlight_tint=(0.008, 0.006, 0.0)),
    # Negative-film character
    "classic_neg": make_look(
        sat=0.80, contrast=0.32, lift=0.03, shoulder=0.975,
        shadow_tint=(0.004, 0.010, 0.014),
        highlight_tint=(0.012, 0.006, -0.004)),
    # B&W with deep blacks (slight red filter for sky drama)
    "acros": make_look(
        sat=1.0, contrast=0.55, shoulder=0.99,
        bw_mix=(0.33, 0.52, 0.15)),
    # Flat cinema look
    "eterna": make_look(
        sat=0.55, contrast=0.0, lift=0.06, shoulder=0.94,
        shadow_tint=(0.0, 0.004, 0.008),
        highlight_tint=(0.006, 0.004, 0.0)),
}


def write_cube(name, look, title):
    fn = os.path.join(OUT, f"{name}.cube")
    with open(fn, "w") as f:
        f.write(f'TITLE "{title}"\n')
        f.write(f"LUT_3D_SIZE {SIZE}\n")
        f.write("DOMAIN_MIN 0.0 0.0 0.0\n")
        f.write("DOMAIN_MAX 1.0 1.0 1.0\n")
        for b in range(SIZE):
            for g in range(SIZE):
                for r in range(SIZE):
                    rr, gg, bb = look(r / (SIZE - 1), g / (SIZE - 1), b / (SIZE - 1))
                    f.write(f"{rr:.6f} {gg:.6f} {bb:.6f}\n")
    return fn


if __name__ == "__main__":
    titles = {
        "velvia": "Velvia-style (saturated landscape slide, approx)",
        "provia": "Provia-style (neutral slide, approx)",
        "astia": "Astia-style (soft portrait slide, approx)",
        "classic_chrome": "Classic-Chrome-style (muted documentary, approx)",
        "classic_neg": "Classic-Neg-style (negative film, approx)",
        "acros": "Acros-style (B&W deep contrast, approx)",
        "eterna": "Eterna-style (flat cinema, approx)",
    }
    for name, look in LOOKS.items():
        fn = write_cube(name, look, titles[name])
        print(f"wrote {fn} ({SIZE**3} entries)")
