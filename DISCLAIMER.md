# ⚠️ DISCLAIMER — Read Before Flashing Custom Firmware

**BY DOWNLOADING OR FLASHING ANY FIRMWARE FROM THIS REPOSITORY, YOU
ACKNOWLEDGE THAT YOU HAVE READ, UNDERSTOOD, AND VOLUNTARILY ACCEPT ALL RISKS
DESCRIBED BELOW. IF YOU DO NOT ACCEPT THESE TERMS, DO NOT USE THIS SOFTWARE.**

## Risks of flashing custom firmware

Flashing **any** firmware — including ours — writes directly to the camera's
NAND flash. Things that can go wrong:

- **Permanent damage ("bricking")** — a failed or interrupted flash (power
  loss, battery dying mid-write, corrupted image, unexpected firmware
  behavior) can render the camera unusable. This is the worst case.
- **Data loss** — photos and videos on the SD card can be lost. Back up
  before flashing.
- **Warranty void** — Samsung does not authorize any of this. Any warranty
  is void.
- **No support** — Samsung will not help you recover from a custom firmware
  problem. This project is maintained by volunteers in spare time.
- **This is unofficial software** — not affiliated with, endorsed by, or
  supported by Samsung. The firmware contains **proprietary Samsung code**
  (the stock firmware base) plus community modifications. It is distributed
  for personal, archival, and educational use only, with no claim of
  ownership over Samsung's code.

## What we did to reduce (not eliminate) the risk

Being honest about the mitigations — they lower the risk, they do not remove it:

- The custom build changes **only the rootfs** (`platform.img`); the updater
  Linux (`vImage`) and bootloaders are **byte-identical to stock 1.15**, so
  the flash process and recovery paths are exactly as Samsung designed them
- The container format is proven: our assembler rebuilds the stock image
  **byte-identical** from its partitions
- Every build must pass a 5-check verification battery (CRCs, stock-partition
  match, UBIFS superblock, rootfs roundtrip, emulated smoke test) before
  release
- The community base firmware (NX300M-MFW) has been flashed by users since 2024
  without a documented brick
- The new rootfs fits the NAND partition with ~15% headroom (2513 of 2891 PEBs)

## Recovery options if something goes wrong

1. **Most failures are recoverable by re-flashing** a known-good firmware
   (stock 1.15 is in the [firmware release](https://github.com/kadalluttu/nx300m-companion/releases/tag/firmware))
   — the updater partition survives most rootfs mistakes
2. **Worst case (dnloader emergency mode)** — the mainboard has a recovery
   mode triggered by shorting two contact pads at power-on, which flashes
   from a **FAT32** SD card **under 1 GB**. Requires case disassembly
   (careful: display ribbon cable). Documented in the
   [samsung-nx-hacks wiki](https://github.com/ge0rg/samsung-nx-hacks/wiki/NX300-Bootloader).

## Pre-flash checklist

- [ ] Battery fully charged (or AC power via USB)
- [ ] SD card is exFAT, firmware file renamed to `nx300m.bin` at the root
- [ ] SD card photos backed up
- [ ] SHA-256 of the downloaded file verified against the release notes
- [ ] You know where the recovery instructions are (above)

## Acceptance

**By flashing this firmware, you affirm that:**

1. You understand the risks, including permanent damage to your camera
2. You accept full personal responsibility for any outcome
3. You will not hold the authors, contributors, or distributors of this
   software liable for any damage, loss, or injury arising from its use
4. You are of legal age in your jurisdiction and own the camera you are
   modifying

This software is provided **"AS IS"**, WITHOUT WARRANTY OF ANY KIND, express
or implied. See [LICENSE](LICENSE) for the full MIT license text.

---

*The repository owner (kadalluttu) has read, understood, and agreed to these
risks for their own camera.* ✅
