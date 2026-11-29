# KDE Route 2 Port Plan

## Non-negotiable boundary

This is a source port of KDE Plasma 6 (Wayland) to XinM APIs. It is not a
KDE-like theme and not a Linux VM. `XinM_Desktop` stays a separate desktop
environment and is beautified independently.

## P0 - Platform foundation

Acceptance: a native Qt 6 `helloworld` window opens, receives keyboard input,
and presents frames through the XinM QPA plugin.

Required:
- QPA plugin skeleton in `ports/kde/platform/xinm`
- framebuffer/DRM-like present path
- keyboard/pointer event queue
- Qt event dispatcher backed by XinM timers/waits
- software raster surface; EGL/GLES is P1

## P1 - Qt 6 + KF6 core

Acceptance: Qt Widgets and QML demo apps run; KF6 CoreAddons/Config/WidgetsAddons
link and initialize; font loading and clipboard work.

## P2 - KDE applications

Acceptance: Dolphin, Kate and Konsole start from the XinM shell and can
read/write `/mnt/data`.

## P3 - KWin + Plasma Shell

Acceptance: KWin starts as a Wayland compositor on XinM, Plasma Shell draws
panel/desktop, session can log in and out. DRM/KMS or a software compositor
backend must be chosen and documented.

## P4 - Production adaptation

Acceptance: Chinese input method, HiDPI, audio, notifications, file dialogs,
power management and suspend/resume are usable.

## Current status

QtBase 6.8.5 is built on the host; the XinM QPA plugin compiles against it and
passes a host smoke test (QWidget window, 1920x1080 software surface, non-black
frame). KDE Frameworks 6.9 ECM/KCoreAddons/KConfig/KWidgetsAddons are built and
installed, and a KF6 `KTitleWidget` app renders text through the XinM QPA plugin
on the host (host-only `QFreeTypeFontDatabase` + DejaVu font). Target XinM
framebuffer/input/threads/font database, KXmlGui, KDE apps, KWin and Plasma are
not wired or built. P0/P1 are partially verified on host only.
