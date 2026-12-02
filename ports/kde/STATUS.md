# Port status — 2026-11-29 (P5)

What this bundle contains: the native Qt/KF6 port layer assembled so far for
running KDE applications on XinM's window system, plus everything needed to
reproduce it. It is **not** a finished KDE desktop.

## Verified working (host build, XinM QPA platform plugin)

| Item | Evidence |
| --- | --- |
| QPA plugin: software surfaces, window mapping, palette, fonts | `docs/kxmlgui-window.png` |
| KF6 core: KCoreAddons, KConfig, KWidgetsAddons, KItemViews, KCodecs, KGuiAddons, KI18n, KColorScheme, KArchive, KConfigWidgets, KIconThemes | P1 bundle |
| KXmlGui menus and toolbar layout | `docs/kxmlgui-window.png` |
| KCharSelect 24.08.3: menus, character grid, annotations | `docs/kcharselect.png` |
| KCalc 24.08.3: menus, keypad | `docs/kcalc.png` |
| XMTerm 24.08.3 (Konsole rebranded): menus, scrollbar, live shell, typed commands | `docs/xmterm.png` |
| QPA scripted keyboard input drives a live application | `docs/kcalc-input.png` (`12+34` → `1234`) |

Qt prefix is 6.8.3 official packages: Core, Gui, Widgets, DBus, Network, Svg,
Sql, Xml, Test, PrintSupport, OpenGL, Concurrent, Multimedia,
MultimediaWidgets, Core5Compat, Qml, Quick, QuickControls2, QuickWidgets,
ShaderTools, plus ICU 73 and DejaVuSans for the font database.

KF6 6.9 frameworks installed: ECM, KCoreAddons, KConfig, KWidgetsAddons,
KItemViews, KCodecs, KGuiAddons, KI18n (with the QML half rebuilt), KColorScheme,
KArchive, KConfigWidgets, KIconThemes, KXmlGui, KCrash, KBookmarks,
KNotifications, KCompletion, KJobWidgets, KService, KWindowSystem, KDBusAddons,
KPty, KAuth, Solid (udisks2 backend stubbed where libudev is missing), Sonnet,
Attica, KPackage, KTextWidgets, KGlobalAccel, KNotifyConfig.

## Known issues

- XMTerm's terminal text drifts: word gaps render wider than one cell because
  Konsole lays text out with proportional metrics while the cell grid is fixed;
  the QPA font database does not yet report the fixed advance Konsole expects.
  Menus, scrollback, PTY and the shell itself work.
- Breeze icons are installed but the application menu still uses Qt's fallback
  standard pixmaps for a few actions.

## Not done

- KIO and KNewStuff builds are running (last two frameworks before KParts).
- KParts, Konsole 24.08.3, Dolphin, Kate: not built.
- KWin and Plasma: not built, not started.
- The QPA is verified against a host Qt only. XinM framebuffer, input events,
  threads and font database are **not wired**: the plugin currently renders to
  `/tmp/xinm-qpa-last.ppm`, not to the kernel's framebuffer.

## Reproducing on this host

    cd ports/kde
    ./scripts/fetch.sh                 # Qt/KF6 source pins (optional; prebuilt Qt used)
    ./scripts/build-kf6-core.sh        # KF6 core layer
    ./scripts/build-kf6-desktop.sh     # desktop layer
    ./scripts/build-kf6-konsole-deps.sh# Konsole dependency layer (waves)
    ./scripts/build-kcharselect.sh
    ./scripts/build-kcalc.sh
    ./scripts/run-qpa-app.sh <binary> <width> <height> <out.png> [input-script]

Input scripts are plain text: `sleep:800`, `type:12+34`, `key:Return`.
Frame output lands in `/tmp/xinm-qpa-last.ppm` unless the QPA is given a real
surface backend.

## Known host quirks

- `git push` over HTTPS is rejected here; `scripts/github_push_files.py` pushes
  through the Contents API instead.
- The guest cannot reach the Ubuntu archive, so CMake, gperf, flex and bison are
  built from source under `host-build/tools`.
- Upstream optional-dependency checks are relaxed by the `*-feature-summary.patch`
  files in `patches/`; each records which optional feature was dropped.

## P11（2026-12-02）：Plasma 6.2.91 桌面真实出图

- `plasmashell 6.2.91` 在 XinM QPA 下运行，1920×1080 全屏输出：品牌壁纸 + 底部 Plasma 面板 + digital clock + 系统托盘。
- 实拍 `docs/plasma-desktop-xinm.png`。不是仿皮：进程是真实 KDE plasma-workspace 二进制。
- 关键补齐：kactivitymanagerd、plasma-desktop 桌面容器插件、38 个 plasmoid 包、wallpaper image 插件、time dataengine。
- 已知缺口见 `PLASMA_STATUS.md`：kicker/pager/icontasks 的 private QML 插件、Qt5Compat 阴影、kwin。
