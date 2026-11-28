# XinM KDE Port (Route 2: native source port)

This directory is the **real KDE source port** workspace. It is not a theme,
not a KDE-like mock, and not a Linux VM.

Target: KDE Plasma 6 (Wayland) running natively on XinM_OS, while
`XinM_Desktop` remains an independent desktop environment.

## Why this is a platform project, not a UI project

KDE Plasma is a stack:

```text
Plasma Shell / KWin
        |
   KF6 Frameworks
        |
   Qt 6 (Core/Gui/Widgets/Qml)
        |
   QPA platform plugin  <-- XinM must provide this
        |
XinM kernel: framebuffer/DRM shim, input, shared memory, threads, event loop
```

A source port means porting the platform layer, not rewriting Plasma widgets.

## Current state

- P0 scaffold only. Qt/KF6/KWin are **not yet built or started**.
- Do not describe this as "KDE ported"; the acceptance bar is a running
  Plasma session.
- The Linux ABI route (running unmodified KDE binaries) is explicitly not used
  here.

## Pins

See `manifest.yaml`. `scripts/fetch.sh` performs shallow source checkout into
`third_party/` (ignored by git). Nothing is committed from upstream.

## Build order

1. QtBase (Core/Gui/Widgets/Qml) with `-platform xinm` QPA plugin.
2. KF6 tier 1/2/3 frameworks.
3. KDE apps (Dolphin/Kate/Konsole).
4. KWin compositor backend (`platform/xinm/kwin`).
5. Plasma Workspace shell.

Each step has a hard acceptance test in `docs/KDE_PORT.md`.
