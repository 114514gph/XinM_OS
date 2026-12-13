# Steam for XinM_OS

XinM_OS ships the official Steam for Linux client, integrated into the Plasma 6
desktop: a XinM Fluent icon in the Kickoff launcher, a desktop entry, and a
launcher that survives the headless Xvfb session.

## What is in here

| Path | Purpose |
| --- | --- |
| `assets/steam.svg` | XinM Fluent Steam icon (purple tile, official Steam mark) |
| `assets/steam.desktop` | Standard desktop entry (`steam`) |
| `assets/steam-xinm.desktop` | Entry that pins the XinM software-rendering profile |
| `scripts/xinm-steam-install.sh` | Installs the client, 32-bit GL/Vulkan stack, icon and entries |
| `scripts/xinm-steam-bootstrap.sh` | First run: downloads the ~370 MB client payload |
| `scripts/xinm-steam-run.sh` | Starts the client inside an XinM session |
| `scripts/xinm-steam-xvfb.sh` | Headless verification session + screenshot |

## Install

```bash
bash scripts/xinm-steam-install.sh      # apt packages, icon, desktop entries
bash scripts/xinm-steam-bootstrap.sh    # first-run client download (once)
```

## Run

```bash
DISPLAY=:107 bash scripts/xinm-steam-run.sh
```

or click **Steam** in Kickoff.

## The native 64-bit client (SteamRT3)

Steam ships two payloads: the legacy 32-bit `ubuntu12_32/steam` supervisor and
the 64-bit SteamRT3 client `steamrt64/steam`. Upstream `steam.sh` already
supports RT3 as an official opt-in: with `STEAM_FORCE_CLIENT=steamrt64` it
unsets `STEAM_RUNTIME` and execs `steamrt64/steam` directly. `xinm-steam-run.sh`
uses that path first, so the client runs natively — no 32-bit supervisor and no
emulator.

That matters on this kernel (6.6.95, ByteDance build): 32-bit threaded programs
abort with `The futex facility returned an unexpected error code`, because the
i386 `futex` syscall only works through `int 0x80` while glibc 2.35 calls it via
`__kernel_vsyscall`. Verified with a freestanding `int 0x80` test (exit 0) and a
plain `gcc -m32` pthread program (SIGABRT). The legacy qemu-i386 path is still
in the script as a diagnostic fallback, but it is not used when `steamrt64`
exists.

## What works, what needs an account

* Client bootstrap and self-update: verified headless. The first run downloads
  the `steam_client_steamrt64` manifest, extracts ~1.1 GB into `package/tmp`,
  installs it, verifies file sizes, then starts the RT3 client (~25 minutes on
  this VM, natively).
* Login window: verified both standalone and on top of the real Plasma session
  (`docs/screenshots/plasma-steam-login.png`, `steam-login-window.png`,
  `steam-update-window.png`) — account name / password / "Sign in" and the
  Steam Mobile QR code both render.
* Store, library downloads and purchases are tied to a Steam account. Signing
  in, downloading a game and paying for it need real credentials, Steam Guard
  and a payment method, which are not part of the image.
* Rendering: the client falls back to software GL (llvmpipe) inside
  pressure-vessel. `libGL error: ... wrong ELF class` lines in
  `logs/console-linux.txt` come from 32-bit helper processes probing the 64-bit
  `swrast_dri.so`; the 64-bit UI itself renders fine. Games that need a 32-bit
  Vulkan/GL driver still need `mesa-vulkan-drivers:i386` and
  `libgl1-mesa-dri:i386`.
* Vulkan probe crash is cosmetic: Steam probes Vulkan with the 32-bit
  `ubuntu12_32/vulkandriverquery`, which aborts like every other threaded
  i386 binary on this kernel (`futex ... unexpected error code`). The core
  dump names that helper, and the sign-in page stays mapped through it —
  measured on a standalone run: the page was still there 3.5 and 10 minutes
  after the abort. `xinm-steam-run.sh` sets `ulimit -c 0` so the abort cannot
  drop multi-hundred-KB core files into the 1.2 GB client tree.

## Platform quirks that break the client

Three things in this VM stop the client after the re-exec into SteamRT, all
handled by `xinm-steam-run.sh` / the session script:

1. **Inherited `LD_LIBRARY_PATH`.** The Plasma prefix exports KDE/Qt library
   paths; pressure-vessel copies them into the container
   (`--env-if-host=LD_LIBRARY_PATH=...`), the runtime resolves host Qt instead
   of its own and the client exits silently. The launcher unsets
   `LD_LIBRARY_PATH`, `QT_PLUGIN_PATH`, `QML2_IMPORT_PATH` before `steam.sh`.
2. **FUSE lock deadlock.** `$HOME` is `hpvs_fs` (FUSE). pressure-vessel takes
   `F_SETLKW` on `steamrt64/pv-runtime/steam-runtime-steamrt/var/.ref`; the
   request sits in `fuse_setlk` in D state forever, so the container never
   starts. The launcher repoints that one lock file at
   `/tmp/xinm-steam-pv-ref` (overlay); the runtime itself stays where it is.
3. **Stale single-instance pipe.** A killed client/container keeps
   `~/.steam/steam.pipe`; the next launch exits at the re-exec step. Test
   sessions clear the `steamrt64/steam`, `steamwebhelper` and `srt-*` processes
   and remove the pipe first.

Don't fight these with `-noreactlogin`-style flags; they are environmental and
the client itself is healthy.
