# Test suite

Three validation scripts, all runnable on a development host without a
camera. They catch exactly the bug classes that shipped in early versions
(case-sensitive `.JPG` matching, watcher stamp races, sticky active-look
resolution, trigger parsing).

| Script | What it covers |
|---|---|
| `test-lutwatch.sh` | **lutwatch.sh daemon end-to-end**: runs a real (path-stubbed) daemon on a scripted photo timeline — `.JPG/.jpg/.JPEG` matching, photos older than boot skipped, the <5 s age-guard **retry** (stamp must not advance past young files), idempotency (`_LUT` sibling prevents regrade), `ACTIVE` look switching without a restart, no duplicate grades over time |
| `test-picker-launch.sh` | **trigger daemon**: double-press launches once, single press/release/other keys ignored, >2 s gap resets, custom key from `picker-key` honored, launch env (`DISPLAY=:0`, tizen-hd) correct |
| `test-picker-nxlut-package.sh` | **binaries + package** (needs the qemu setup from `docs/toolchain.md`): all 8 picker items apply+persist, firmware-LUT fallback chain, garbage `ACTIVE` tolerated, all 8 shipped LUTs grade a real JPEG (valid + actually changed), zip contents/exec bits/CRLF, ARM ELFs valid, hello is v2, `sh -n` on all scripts |
| `test-stackwatch.sh` | **auto night mode**: 20 MP singles ignored, bursts grouped + stacked once (correct first-frame output name, all frames), young-file retry, STACK_MAX immediate, short groups dropped, and a capstone with the real ARM `nxstack` binary under qemu driven end-to-end by the daemon (10 checks) |

Run: `bash tests/test-lutwatch.sh` etc. Exit 0 = all pass.
The lutwatch/picker-launch scripts stub paths and binaries into a scratch
tree — they never touch real camera state.
| `test-wifi.sh` | **Wi-Fi join script**: disabled without `wifi.conf`, conf parsing, wpa config generation, wext-failure fallback, DHCP + IP logging + agent announcement, open networks (11 checks) |
