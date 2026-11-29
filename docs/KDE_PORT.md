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

Qt 6.8.3 official prebuilt binaries are installed under
`ports/kde/host-build/qt-official`; the XinM QPA plugin compiles against them
and passes a host smoke test (1920x1080 software surface, non-black frame, real
text with a host `QFreeTypeFontDatabase`). KDE Frameworks 6.9 ECM, KCoreAddons,
KConfig, KWidgetsAddons, KItemViews, KCodecs, KGuiAddons, KI18n, KColorScheme,
KArchive, KConfigWidgets, KIconThemes, KXmlGui, KCrash, KBookmarks and
KNotifications are built and installed under
`ports/kde/host-build/kf6-install`. A `KXmlGuiWindow` smoke test now renders its
menu bar (`Settings Help`) and central label through the QPA plugin; evidence is
`ports/kde/docs/kxmlgui-window.png`.

KCrash 6.9, KBookmarks 6.9, KNotifications 6.9 and the real KDE applications
KCharSelect 24.08.3 and KCalc 24.08.3 are built. KCharSelect renders its menus,
character grid, Unicode annotations and clipboard button at 1100x700 through
the QPA plugin (evidence: `ports/kde/docs/kcharselect.png`). KCalc renders its
menus and keypad (evidence: `ports/kde/docs/kcalc.png`). The QPA window now seeds its geometry from
`QWindow::geometry()`, which is required for non-KXmlGui windows; without it
they report 0x0 and never map.

Target XinM framebuffer/input/threads/font database are still not wired;
Dolphin, Kate, Konsole, KWin and Plasma are not built or started. P0 is
verified on host only, P1 is partially verified, and P2 has one real
application render. This is not yet "KDE ported".
