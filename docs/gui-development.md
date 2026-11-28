# Camera GUI Development

Four ways to put features on the NX300M's touchscreen, ranked by effort.

## The GUI stack

X.org + EFL/Edje (Enlightenment 1.2, elementary 1.0.99, `ELM_THEME=tizen-hd`).
The camera app `di-camera-app-nx300` **is** the X session (started by
`/usr/lib/X11/xinit/xinitrc`). Layout lives in 33 `.edj` theme files
(one per screen); behavior lives in the app binary; state in `vconf` keys.

## Path A — restyle existing screens (Tier 2: firmware mod)

Decompile → edit → recompile the Edje themes with the camera's **own** tools
(they run under qemu on your PC — see
[toolchain.md](toolchain.md) §5):

```sh
edje_decc /usr/share/edje/di-camera-app-nx300/slp_edc_liveview.edj
# edit slp_edc_liveview.edc (positions, colors, images, new overlay parts)
edje_cc -id . modified.edc modified.edj
```

Verified working: liveview theme decompiles to 593 lines of readable EDC,
and a roundtrip compile→decompile preserves the content.
**Limit:** layout only — new parts need app code to populate them.

## Path B — companion EFL app on the SD card ✅ (this repo)

The full widget toolkit is on the camera. Cross-compile an ARM binary against
the camera's EFL (see [`hello-efl/`](../hello-efl/) +
[toolchain.md](toolchain.md)), drop it on the SD card, launch from
`autoexec.sh`:

```sh
export DISPLAY=:0 ELM_THEME=tizen-hd
/mnt/mmc/myapp &
```

Native buttons, lists, your own `.edj` themes — **no firmware flash
needed**, updates are just file copies. This is the recommended path for
new interactive features.

Render proof: `docs/nx_hello_tizen_hd.png` — a demo app rendered by the
camera's own theme engine under emulation.

**On-device caveats:** the fullscreen camera app may layer above/below your
window (z-order is the first thing to tune); always set `ELM_THEME=tizen-hd`
(the default theme misbehaves).

## Path C — patch the camera app (Tier 4: binary mod)

Menu entries are `MENU_*` tables inside `di-camera-app-nx300`; the dev-menu
items already exist but are gated by `nx_dev.adj` (read by the app +
`libproduction-mode.so` + `libcapture-fw`). Hex-patching the gates/tables is
the NX1/NX500 community's approach on the same firmware family. Hardest,
deepest integration.

## Path D — hidden dev menu (Tier 1: zero dev work)

Copy `nx_dev.adj` to the SD root, then in AUTO mode:
`Down, OK, Up, OK, Right`, hold Exposure-Comp + press OK, release.
Unlocks: movie recording limit removal, no-lens shutter release,
AF-fail release, and more.

## Automation reference

`st key push|release|click <s1|s2|up|down|left|right|ok|menu|fn|ev|rec|...>`
injects key events; `st key touch click <x> <y>` taps the (rotated, 480×800)
touchscreen. Samsung's own test scripts live in `/usr/scripts/`
(`capture.sh`, `warmboot.sh`, …) — copy the vendor's patterns instead of
inventing your own.
