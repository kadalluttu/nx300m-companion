# hello-efl — companion GUI app framework for the NX300M

A minimal but complete example of a native EFL (Enlightenment) app that runs
**on the camera's own touchscreen** — launched from the SD card, no firmware
modification beyond the one-time MFW flash.

## What the demo does

`hello.c` builds a window with:
- a white background
- a label ("Hello from the SD card!")
- a button with a press counter (proves the event loop + callbacks work)

Plus two test hooks:
- `NX_AUTOKILL=1` — exit cleanly after 3 s (headless smoke test)
- `NX_SHOT=/path` — after 2.5 s, dump the rendered window pixels (raw ARGB)
  and exit — screenshot mode for verifying rendering off-camera

## Build

See [docs/toolchain.md](../docs/toolchain.md) for the full environment
setup. Then:

```sh
./build.sh hello.c hello
```

`build.sh` uses the `imagedev` sysroot (Samsung's own dev image from the OSS
release) so the binary links against the camera's exact library versions.

## Headless test (before the camera)

```sh
ELM_ENGINE=buffer ELM_THEME=tizen-hd DISPLAY= NX_AUTOKILL=1 \
    qemu-arm-static -L <extracted-rootfs> ./hello
# or with screenshot:
ELM_ENGINE=buffer ELM_THEME=tizen-hd DISPLAY= NX_SHOT=/tmp/shot.raw \
    qemu-arm-static -L <extracted-rootfs> ./hello
```

Always `ELM_THEME=tizen-hd` — the default theme renders a degenerate layout
(buffer-engine artifact; on-device X11 behaves better, but tizen-hd is
correct everywhere).

## Deploy on the camera

```sh
# in autoexec.sh (after X and di-camera-app are up, ~12 s after boot):
(
  sleep 12
  export DISPLAY=:0 ELM_THEME=tizen-hd
  /mnt/mmc/hello &
) &
```

Render proof: `docs/hello_app_tizen_hd_render.png` — the demo rendered by the
camera's own theme engine (via the buffer engine under emulation).

## On-device caveats

- The fullscreen camera app may layer above/below your window — z-order is
  the first thing to tune on hardware
- The camera display is 480×800, rotated (origin bottom-left)
- React to camera state via `vconftool` (`memory/*` keys) and inject events
  with `st key …` — see [docs/gui-development.md](../docs/gui-development.md)
