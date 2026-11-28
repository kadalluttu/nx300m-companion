# Cross-Compilation Toolchain (no root required)

How to build ARM binaries that run natively on the NX300M, linked against
the camera's **exact** library versions — and how to test them under
emulation before the camera ever sees them. Everything works as an
unprivileged user.

## 1. Cross-compiler

The camera is **softfp EABI5** (not hard-float) → use `arm-linux-gnueabi`:

```sh
mkdir -p ~/xtool && cd ~/xtool
apt download gcc-arm-linux-gnueabi binutils-arm-linux-gnueabi \
             cpp-13-arm-linux-gnueabi gcc-13-arm-linux-gnueabi \
             libgcc-13-dev-armel-cross
for d in *.deb; do dpkg-deb -x "$d" sysroot-x86; done

# run as (libbfd lives under the x86 lib dir):
export LD_LIBRARY_PATH=~/xtool/sysroot-x86/usr/lib/x86_64-linux-gnu
XT=~/xtool/sysroot-x86/usr/bin/arm-linux-gnueabi-gcc
```

Build flags: `-marm -march=armv7-a -mfloat-abi=softfp -mfpu=neon`

## 2. Sysroot: Samsung's own dev image

The [OSS source release](https://nxfiles.nx.tc/files/NX300M/Source/) contains
`TIZEN/project/NX300M/imagedev` — a complete **development rootfs** with
headers and dev symlinks, version-matched to the camera:

```sh
tar xzf oss-source.tar.gz --strip-components=4 \
    ./TIZEN/project/NX300M/imagedev   # then flatten the nested dir
SYS=~/nx300m-firmware/imagedev
```

Two fixes needed (UBIFS extraction artifacts):

1. **CRT startup objects are missing** — take `crt1.o, crti.o, crtn.o` from
   Debian wheezy armel `libc6-dev` **2.13** (exact glibc match; get it from
   `snapshot.debian.org`, pool path `pool/main/e/eglibc/`) into `$SYS/usr/lib`.
2. **glibc dev links** — create as *hardlinks* (plain symlinks confuse `ld`
   under `--sysroot`): `ln -f lib/libm-2.13.so usr/lib/libm.so` (same for
   rt/pthread/dl/resolv/util/crypt).

Also rewrite absolute symlinks to relative ones in-tree
([`tools/fix_symlinks.py`](../tools/fix_symlinks.py); 151 fixed on a fresh
extraction).

## 3. Build

See `hello-efl/build.sh`. Essential points:

- `--sysroot=$SYS` — but gcc's internal headers (`stddef.h`, …) get hidden,
  add them back with `-I ~/xtool/sysroot-x86/usr/lib/gcc-cross/arm-linux-gnueabi/13/include`
- EFL include flags: copy from `$SYS/usr/lib/pkgconfig/elementary.pc`
  (Samsung's own flags: `elementary-1`, `eina-1`, `eina-1/eina`, `ecore-1`,
  `evas-1`, `edje-1`, `edbus-1`, `ethumb-1`, glib, dbus, freetype2, …)
- Link line from the same `.pc` file:
  `-lelementary -lm -leet -levas -lrt -lecore -leina -lecore_evas -lecore_file
   -ledje -lefreet -lefreet_mime -lefreet_trash -ledbus -ldbus-1 -lpthread
   -lethumb_client -lecore_imf -lecore_con`
- Resulting `DT_NEEDED` is only camera-native sonames
  (`libelementary.so.1`, `libc.so.6`, `ld-linux.so.3`, `libgcc_s.so.1`) —
  nothing to ship, the camera already has everything

## 4. Headless testing under qemu (before the camera)

```sh
apt download qemu-user-static && dpkg-deb -x qemu-user-static*.deb qemu
# UBIFS extraction loses +x bits — restore them on the tools you run:
chmod +x $ROOTFS/usr/bin/* $ROOTFS/bin/busybox

qemu-arm-static -L $ROOTFS ./your-binary        # $ROOTFS = extracted runtime rootfs
```

- Always `LC_ALL=C` (glibc 2.13 hits a locale assertion otherwise)
- `env -u LD_LIBRARY_PATH` — don't leak host lib paths into the guest
- EFL apps: `ELM_ENGINE=buffer DISPLAY= NX_AUTOKILL=1 …`
- **Use `ELM_THEME=tizen-hd`** — the default theme renders a degenerate
  layout; the camera theme renders properly
- Screenshots: `ecore_evas_buffer_pixels_get()` → raw ARGB dump → analyze
  offline (see `hello-efl/hello.c`'s `NX_SHOT` mode)

## 5. Bonus: running the camera's own tools on your PC

The rootfs ships `edje_decc`/`edje_cc` (Edje theme decompiler/compiler) —
they run fine under qemu, so you can decompile and rebuild the camera's GUI
themes on the host. One trick: `edje_cc` spawns its preprocessor `epp` via
`system()` → the *host* shell runs it → ARM binary = ENOEXEC. Fix: replace
`$ROOTFS/usr/lib/edje/utils/epp` with a host shell wrapper that execs
`qemu-arm-static -L $ROOTFS …/epp.real "$@"`.

## 6. Deploy

Copy binaries to the SD card, launch from `autoexec.sh`
(MFW firmware required). No installation, no firmware rebuild.
