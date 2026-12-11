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

## The 32-bit futex problem

`steam` is a 32-bit binary. On this kernel (6.6.95, ByteDance build) the i386
`futex` syscall works through `int 0x80` but returns `ENOSYS` through the
`__kernel_vsyscall`/`sysenter` path that glibc 2.35 uses, so every threaded
32-bit program dies with:

```
The futex facility returned an unexpected error code.
```

Verified with a freestanding `int 0x80` test (exit 0) and a plain
`gcc -m32` pthread program (SIGABRT). qemu-i386 emulates the syscall layer, so
`xinm-steam-run.sh` starts the 32-bit supervisor under qemu and lets the
64-bit `steamwebhelper` run natively.

## What works, what needs an account

* Client bootstrap, self-update, login window: verified headless.
* Store, library downloads and purchases are tied to a Steam account. Signing
  in, downloading a game and paying for it need real credentials and a payment
  method, which are not part of the image.
* Status: the desktop entry and icon are installed and verified in Plasma, but
  the client UI is not up yet. After the first bootstrap the launcher unpacks
  `steam_client_steamrt64` (~1.4GB); under `qemu-i386` this runs at ~0.4MB/s and
  restarts from scratch on every relaunch, so no login window has appeared.
* Games themselves need a 32-bit Vulkan/OpenGL driver; `mesa-vulkan-drivers:i386`
  and `libgl1-mesa-dri:i386` are installed for llvmpipe.
