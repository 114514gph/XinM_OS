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

## Current state (2026-11-29)

Host bring-up, all under `host-build/` and **not** committed:

- Qt 6.8.3 official prebuilt packages (`qtbase`, `qtsvg`, `icu` 73) live in
  `host-build/qt-official`; `libicui18n.so.73`, `libicuuc.so.73` and
  `libicudata.so.73` are bundled because the host only has ICU 70.
- The XinM QPA plugin (`platform/xinm`) compiles against that Qt and provides a
  1920x1080 software surface. A host font database (`QFreeTypeFontDatabase`)
  loads `host-build/qt-official/lib/fonts/DejaVuSans.ttf`.
- KDE Frameworks 6.9 are built and installed in `host-build/kf6-install`:
  ECM, KCoreAddons, KConfig, KWidgetsAddons, KItemViews, KCodecs, KGuiAddons,
  KI18n, KColorScheme, KArchive, KConfigWidgets, KIconThemes, KXmlGui,
  KCrash, KBookmarks, KNotifications.
- `tests/kf6-smoke` renders a KF6 `KTitleWidget` with real text through the
  QPA plugin.
- `tests/kxmlgui-smoke` constructs a real `KXmlGuiWindow`, calls `setupGUI()`
  with a 900x520 default size, and renders its menu bar (`Settings Help`) plus
  its central label through the QPA plugin. Evidence:
  `docs/kxmlgui-window.png`.
- KCharSelect 24.08.3 is built as a real KDE application and runs through the
  QPA plugin at 1100x700: menus, the character table, Unicode annotations and
  the clipboard button all render. Evidence: `docs/kcharselect.png`.
  KCrash logs an OpenGL-context probe warning because the software QPA has no
  GL context yet; the warning is non-fatal.
  The smoke test disables `Qt::WA_DeleteOnClose` because `KMainWindow` deletes
  itself on close; this is normal KDE behaviour, not a port workaround.
- KCalc 24.08.3 is the second real KDE application. Its menus and calculator
  keypad render through the QPA plugin; evidence: `docs/kcalc.png`. The result
  display is blank at startup because `KCalcDisplay` clears `text_` on its
  initial `EventReset` (`kcalc_display.cpp:232`), not because of the QPA: the
  QPA now replays keystrokes (`XINM_QPA_SCRIPT`), and feeding `12+34` makes the
  display show `1234` (`docs/kcalc-input.png`). Host build needs
  `libgmp-dev`/`libmpfr-dev`.
- The QPA plug-in gained three things a headless bring-up needs:
  `XINM_QPA_SCRIPT` replays `sleep:`/`type:`/`key:` lines into the focused
  window so real applications can be driven to a meaningful frame;
  `propagateSizeHints()` clamps 0x0 toplevels to 1024x720 (a compositor never
  maps a zero-sized window, and KDE apps that call `setupMenuBar()` without a
  default size asked for one); and mapping a toplevel reports
  `handleFocusWindowChanged` so keyboard input has a target.
- Qt prefix now also carries PrintSupport, Multimedia (FFmpeg), Core5Compat,
  Qt Quick (qtdeclarative) and Shader Tools, which KIO/KNewStuff and Plasma
  need later.
- KF6 dependency layer for Konsole is installed: KCompletion, KJobWidgets,
  KService, KWindowSystem, KDBusAddons, KPty, KAuth, Solid, Sonnet, Attica,
  KPackage, KTextWidgets, KGlobalAccel, KNotifyConfig. KIO and KNewStuff are
  the last two before KParts/Konsole.
- Host tooling is vendored under `host-build/tools` (CMake 3.31.6, gperf,
  flex 2.6.4, bison 3.8.2) because the guest network cannot reach the Ubuntu
  archive.
- Konsole 24.08.3 is built from `third_party/konsole` and installed as
  `xmterm` (this tree renames the executable; its desktop entry and
  `Exec=` follow). `scripts/build-konsole.sh` builds four targets:
  `konsole`, `konsolepart` (the KParts terminal component, installed to
  `lib/x86_64-linux-gnu/plugins/kf6/parts/konsolepart.so`), and the
  `konsole_quickcommandsplugin` / `konsole_sshmanagerplugin` plugins
  (`.../plugins/konsoleplugins/`). It also installs the two runtime
  libraries, the XMLGUI layouts under `share/kxmlgui5/xmterm/` (KF6's
  kxmlgui still looks under the `kxmlgui5` path, and the branding names the
  component `xmterm`), the desktop-entry extras upstream's desktop/CMakeLists
  installs (kglobalaccel entry, notifyrc, konsolerun servicemenu, appdata)
  and regenerates the icon-theme caches. The XinM rename lives in
  `patches/konsole-xinm-xmterm-branding.patch` and is applied idempotently.
  Upstream 24.08.3 has no KCModule/KCM at all (its settings are the in-app
  Configure dialog), so there is no KCM left to build for this release.
  The Plasma Xvfb session starts `xmterm` (`plasma-konsole.png`) and runs
  `xinm-konsole-part-probe` (`scripts/build-konsole-part-probe.sh`), which
  embeds the KPart in a QMainWindow, sends a command through
  `TerminalInterface`, lists the two plugins with their factory load state and
  captures `docs/screenshots/plasma-konsolepart.png`; the machine-readable
  results go to `/tmp/xinm-konsole-part.txt`.
- The native system tray is built: `scripts/build-systemtray.sh` compiles
  the `org.kde.plasma.systemtray` container, the private tray model, its QML
  plug-in and the `statusnotifierwatcher` kded module. The panel uses it
  instead of the earlier `org.xinm.status` placeholder, and
  `scripts/build-sni-test.sh` provides a real StatusNotifierItem client
  (`xinm-sni-test`) used to verify item registration during the Xvfb session.
- Notifications are hosted by the tray again: `scripts/build-notifications.sh`
  builds the `org.kde.plasma.notifications` applet plug-in, which is what
  registers the `org.kde.plasma.private.notifications` QML module at load time
  (without it the tray item only showed
  `module "org.kde.plasma.private.notifications" is not installed` and
  plasmashell never became the `org.freedesktop.Notifications` server). The
  script also applies two QML patches: null guards in `global/Globals.qml` and
  a non-looping toast body width in `delegates/DelegatePopup.qml`, and it
  refuses to finish when a dependency of the installed plug-in is unresolved.
- Legacy XEmbed icons are bridged too: `scripts/build-xembedsniproxy.sh`
  builds and installs the plasma-workspace `xembedsniproxy`, which claims
  `_NET_SYSTEM_TRAY_S0` and republishes docked windows as SNI items.
  `scripts/build-xembed-probe.sh` builds `xinm-xembed-probe`, a minimal
  Xlib tray client with a purple `X` icon; the session starts the proxy two
  seconds before the panel and verifies the resulting SNI item
  (`Id=XinM XEmbed Probe`). The reverse path is verified end to end by
  `scripts/xembed-tray-actions-test.sh`: it finds the icon by pixel scan and
  requires a real button event inside the client for every input Plasma turns
  into an SNI call — Activate (`Button1`, plus a republished `IconPixmap` as
  the probe repaints `#7C3AED` -> `#A855F7`), SecondaryActivate (`Button2`),
  ContextMenu (`Button3`) and Scroll (`Button4/5`) — and each of the latter
  three leaves a white marker in the icon's bottom row, so the republished
  pixels are checked too. Plasma 6.2 calls
  `org.kde.StatusNotifierItem.ProvideXdgActivationToken` before every
  Activate; the 6.2.91 adaptor XML here did not declare it and every click
  logged a D-Bus error
  (`patches/plasma-workspace-xinm-xembedsniproxy-activation-token.patch`).
  `SNIProxy::Scroll` compared the orientation against a lowercase
  `"vertical"` while the tray sends `"Vertical"`, so every wheel step took the
  horizontal branch and scrolled legacy clients sideways; the comparison is
  case-insensitive now, and the injected wheel event reports the pointer
  position instead of `0,0`
  (`patches/plasma-workspace-xinm-xembedsniproxy-scroll.patch`).
  The systemtray QML `KSortFilterProxyModel`
  binding loop is fixed by keeping the source model in its own property
  (`patches/plasma-workspace-xinm-systemtray-model.patch`).
  The same pattern fixed the System Tray Settings dialog's Entries page:
  binding `ConfigEntries.qml`'s `KSortFilterProxyModel.sourceModel` straight
  to `Plasmoid.configSystemTrayModel` raised `Binding loop detected for
  property "sourceModel"` while the page was created; it now resolves the
  model once into `iconsPage.configSystemTrayModel`
  (`patches/plasma-workspace-xinm-systemtray-config-entries.patch`).
  The same patch stages Entries-page shortcut edits in
  `iconsPage.pendingShortcuts`: capturing a shortcut in a `KeySequenceItem`
  no longer calls `KGlobalAccel::setShortcut` on the dialog's detached
  `Plasmoid` copy behind its back, which used to register and persist the
  shortcut immediately while Apply stayed disabled and Cancel could not take
  it back. `updatePendingShortcut` keeps one pending entry per item id (and
  drops it when the capture equals the live `globalShortcut`), the delegate
  shows the pending sequence and enables Apply/OK, and only `saveConfig()`
  writes `change.applet.globalShortcut` on Apply/OK.
  With the private Clipboard QML module built, the Clipboard row also gains a
  visible 78 px configure button next to its shortcut clear button.
  The Clipboard applet itself now loads its real UI:
  `scripts/build-clipboard-applet.sh` builds and installs the previously
  unbuilt `org.kde.plasma.private.clipboard 0.1` QML module
  (`libklipperplugin.so` plus `ClipboardMenu.qml`/`KlipperPopup.qml` and the
  item delegates) and `libklipper.so.6.2.91` (`org.kde.klipper` D-Bus service,
  `HistoryModel`, X11/Wayland clipboard monitor). The build needs
  `libwayland-dev` and `libxcb-util-dev` on the host, and the installed
  plug-in needs `libqrencode.so.4` (`libqrencode4`) at runtime; the script
  fails if any `ldd` dependency is unresolved. The session exports
  `KLIPPER_DATABASE=$RUNTIME_BASE/klipper/history.sqlite` so Klipper history
  is rebuilt empty per Xvfb session instead of touching
  `~/.local/share/klipper/history3.sqlite`. `assets/icons/XinM/scalable/apps/
  klipper-symbolic.svg` replaces the dark Breeze symbolic icon with a light
  purple Fluent clipboard.
  Searching inside the open Clipboard popup used to lose the whole popup:
  pressing Escape while the header `SearchField` had focus bubbled straight
  to the system tray's `ExpandedRepresentation` (the `ClipboardMenu`
  ScrollView never saw it), closing the popup and dropping the filter. The
  outer Clipboard applet representation now handles Escape when
  `stack.depth === 1` and `filter.text` is non-empty, clearing the search and
  keeping the popup open; Escape with an empty filter still falls through to
  close the popup, and pushed Edit/Barcode pages keep their own handling
  (`patches/plasma-workspace-xinm-clipboard-search-escape.patch`, which also
  leaves a non-empty "No matches" state eligible in `ClipboardMenu`'s key
  handler). `scripts/tray-settings-dialog-test.sh` seeds both
  `XinM Clipboard r23 marker` and the newer `XinM Clipboard r24 search
  marker`, checks the unfiltered two-row list against a `r23`-only filtered
  row (one row, narrower top text), appends `zzz` to reach the centered
  "No matches" placeholder with zero rows, and verifies one Escape clears
  the filter while the popup stays open and both rows return (16 px diff,
  pointer moved off the field so its `Ctrl+F` tooltip does not skew the
  comparison); once the filter is empty the handler declines the event and
  Escape falls through to close the popup (checked in a quick diagnostic,
  where the popup window disappears after the second Escape). The header
  Clear History action is also exercised: Cancel in the
  "Clear Clipboard History" confirmation keeps both entries, reopening the
  popup and pressing Delete empties `getClipboardHistoryMenu` to `(@as [],)`
  and hides the applet.
  The search filter now matches typed text literally. `ClipboardMenu.qml`
  used to bind `KSortFilterProxyModel.filterRegularExpression` directly to
  `RegExp(filter.text, "i")`: a lone `[` or `(` threw `SyntaxError: Invalid
  regular expression` in the QML log and left the previous unfiltered rows
  on screen, while `.` acted as a regular-expression wildcard and matched
  every entry. `escapeRegExp()` escapes `.*+?^${}()|[]\` before constructing
  the case-insensitive RegExp (empty input still yields `RegExp("")` and
  matches everything), so the fix also prevents regex injection/backtracking
  from user input (`patches/plasma-workspace-xinm-clipboard-filter-literal.patch`).
  The test types `.` and `[` and asserts zero text bands ("No matches") plus
  zero `SyntaxError` / `Invalid regular expression` lines in the shell log,
  types uppercase `R23` to prove the case-insensitive literal match still
  finds the lowercase r23 marker, and clicks the search field's clear X to
  verify the two-row baseline returns with the popup still open. The
  whole-session QML audit now counts `syntaxerror` alongside `typeerror` /
  `referenceerror` so warning-only JavaScript exceptions cannot slip past a
  green shell run.
  URL clipboard entries render through `UrlItemDelegate`, which had two bugs
  in the same expression pair: `additionalItems` was written as
  `menuItem.model?.display.split(" ").length ?? 0 - maximumNumberOfPreviews`,
  parsed by JavaScript precedence as `length ?? (0 - max)` so a single URL
  showed a bogus `+1` and six URLs showed `+6` instead of `+1`; and the
  preview `ListView.model` split `menuItem.model?.display` without guarding
  `display` itself, throwing `Cannot read property 'split' of undefined`
  when a delegate was reused before the role arrived. The delegate now
  normalises once into
  `urlList = String(menuItem.model?.display ?? "").split(" ").filter(url =>
  url.length > 0)`, uses `urlList.slice(0, maximumNumberOfPreviews)` for the
  tiles and `Math.max(0, urlList.length - maximumNumberOfPreviews)` for the
  overflow badge, and decodes file names through a try/catch `urlLabel()`
  helper (`patches/plasma-workspace-xinm-url-delegate-overflow.patch`).
  `scripts/clipboard-seed-url.py` owns the X11 clipboard with a real
  PySide6 `QMimeData.setUrls()` list (xclip is text-only, so Klipper never
  picks the URL delegate with it); the test seeds one and six local PNG URLs,
  opens the real popup, asserts the single-URL overflow slot has zero ink
  pixels, six URLs show five preview tiles plus `+1` (25 ink pixels / 10
  columns), and the shell log stays free of UrlItemDelegate TypeErrors.
  Note the preview tiles fall back to the theme image icon with the file name
  overlay because the port has no KIO thumbnailer plug-ins built; tile count,
  labels and overflow badge are what this pass verifies. The Clear History
  "Do not ask again" checkbox is exercised too: ticking it before Delete lets
  a second Clear History click clear immediately without a 419x122
  confirmation dialog, with the popup hiding along with the emptied applet.
  Hovering a Clipboard row now exposes its four actions (copy text, QR/barcode,
  edit, remove) and the pushed Barcode/Edit pages are exercised end to end.
  `BarcodePage` used to keep showing the previous QR code when Data Matrix was
  selected because `third_party/prison` (v6.9.0) had been configured without
  any barcode backend (`HAVE_DMTX=0`, `HAVE_ZXING=0`), so
  `Prison::Barcode::create(DataMatrix)` returned nullopt and the bitmap update
  was skipped; `scripts/build-prison.sh` now configures the already-built
  Prison tree with `-DWITH_QUICK=ON` against the host `libdmtx-dev`,
  `libqrencode-dev` and `libzxingcore-dev`, asserts both `HAVE_DMTX=1` and
  `HAVE_ZXING=1`, and validates `ldd` links to
  `libdmtx.so`/`libqrencode.so`/`libZXing.so`. `BarcodePage.qml` also restores focus to
  `barcodeView` when its type menu closes (`focus: true` plus
  `Menu.onClosed: barcodeView.forceActiveFocus()`): without it, closing the
  menu with Escape left the page without an active item, so the next Escape
  no longer returned to the Clipboard list
  (`patches/plasma-workspace-xinm-barcode-page-focus.patch`). The test covers
  Data Matrix rendering (QR vs Data Matrix pixel diff), persistence across
  reopen, menu-Escape return, switching back to QR, EditPage append + Escape
  discard, Save, Cancel, row-click copy/reorder and per-row remove.
  `BarcodePage`'s `valid` and `fit` checks now compare against Prison's
  `minimumWidth`/`minimumHeight` (the unscaled module matrix that
  `Barcode::toImage()` requires) instead of `implicitWidth`/`implicitHeight`
  (the 2x/4x preferred bitmap size). Requiring the preferred size made
  Code 128 and Code 39 on ordinary 20+ character clipboard text show
  "There is not enough space to display the QR code" even though the
  barcode fits at 1x; the test now switches the 32-character r24 row to
  Aztec, Code 128 and PDF417, the 25-character r23 row to Code 39, restores QR
  pixel-identically, and proves Code 93 on a fresh short `XINM28` entry
  (Code 93's shift-expanded ASCII makes the long marker legitimately too
  wide at 1x, so that boundary stays a placeholder)
  (`patches/plasma-workspace-xinm-barcode-scaled-fit.patch`).
  Enabling ZXing-cpp in Prison also makes the remaining Prison formats,
  PDF417 and EAN-13, available in the type menu
  (`patches/plasma-workspace-xinm-barcode-zxing-types.patch`); the test
  renders PDF417 on the 32-character r24 row and seeds a 12-digit numeric
  `590123412345` entry for EAN-13 (ZXing computes its check digit; non-numeric
  text legitimately shows the "Creating barcode failed" placeholder), checks
  both bitmaps against their QR baselines, persists/reads back
  `barcodeType=PDF417`/`EAN13`, restores QR and confirms config cleanup.
  `BarcodePage` also has a header save button (`document-save`) that exports
  the currently rendered barcode with `grabToImage(...).saveToFile(...)` to
  the standard Pictures location as
  `XinM-barcode-<TypeCode>-<YYYYMMDD-HHmmss-zzz>.png`. File URLs are built by
  decoding the StandardPaths URL once and percent-encoding every path segment
  (`pathFromUrl` / `fileUrlFromPath` / `fileUrlInFolder`), so folder names
  containing spaces, `#`, `?`, `%` or non-ASCII characters survive QUrl
  parsing and reach `saveToFile()` unchanged. If Pictures is unavailable or
  `saveToFile()` fails (for example a missing or read-only `~/Pictures`
  directory), it retries once in the Home location when that is a different
  folder; toast paths are URL-decoded so spaces and non-ASCII directory names
  are shown literally. The button is disabled while the barcode is invalid or
  does not fit, and while a save is in flight; a transient purple-bordered
  toast reports the saved path or failure and hides again after 3.2 s
  (`patches/plasma-workspace-xinm-barcode-save-png.patch`).
  The test clicks it on the QR baseline, verifies the new file is a real PNG
  with the expected dimensions and barcode ink, checks the toast pixels and
  pixel-identical restoration after it expires, and removes only the new file.
  It then makes `~/Pictures` read-only for a second click (restoring the
  original mode immediately), verifies the PNG lands in Home with a transient
  toast and no new Pictures file, and cleans up only that Home file. A third
  pass moves `~/Pictures` aside completely and restores it immediately after
  the click, proving the missing-directory fallback and folder restoration;
  saving again on the persisted Data Matrix page must export a
  `DataMatrix`-named PNG and clear its own toast. The same probe also saves
  from the Aztec, Code 128, PDF417, Code 39, Code 93 and EAN-13 pages
  (`barcode_save_probe`): each exported file must carry its own `TypeCode`
  in `XinM-barcode-<Type>-<timestamp>.png`, be a `432x356` PNG with barcode
  ink, show a transient toast, and return to pixel-identical page pixels
  after 3.6 s, so all eight supported barcode types now have end-to-end
  save assertions. A standalone component probe
  also runs the real `BarcodePage` under fake Homes containing `#` / `?` /
  Unicode (decoded toast + PNG) and under a read-only Home with no Pictures
  (`Could not save the barcode image`, no file) to cover the both-unwritable
  branch.
  `BarcodePage`'s barcode menu now also configures the foreground/background
  colours: after the 8 barcode types a disabled "Barcode colors" section
  header precedes three checkable presets — Classic (`#000000` on `#FFFFFF`,
  the default), Inverted (`#FFFFFF` on `#000000`) and XinM purple on white
  (`#4C1D95` on `#FFFFFF`). The applet config schema gains
  `barcodeForegroundColor` / `barcodeBackgroundColor` string entries
  (`contents/config/main.xml`); `main.qml` passes them through
  `ClipboardMenu.qml` to `BarcodePage.qml`, which validates stored values as
  `#RRGGBB` (falling back to black/white for absent or malformed strings),
  binds them to the real `Prison.Barcode` item so the page repaints
  immediately, and writes both keys when a preset is clicked. Classic,
  Inverted and XinM purple are marked from the resolved colours, leaving any
  other valid custom pair unmarked; the whole menu is built from one
  synchronous Instantiator model so the 8 types, section header and 3 presets
  stay in deterministic order. `scripts/build-clipboard-applet.sh` now also
  installs and `cmp`-checks the edited `contents/config/main.xml` so a stale
  prefix copy cannot drop the defaults. The test captures the expanded menu,
  checks exact `#000000` / `#FFFFFF` / `#4C1D95` pixel counts on Inverted and
  Purple pages, asserts config writes of `barcodeForegroundColor` and
  `barcodeBackgroundColor`, saves PNGs in both palettes and verifies the
  exported PNG's opaque foreground/background pixel counts, proves Purple
  survives leaving and reopening `BarcodePage`, and finally restores Classic
  pixel-identically to the QR baseline before the Data Matrix flow continues.
  `patches/plasma-workspace-xinm-barcode-color-presets.patch` records the
  BarcodePage/ClipboardMenu/main/config edits.
  `BarcodePage` now has a dedicated header layout button (`transform-scale`,
  between the Return button and the save button) opening a second menu for
  barcode size and margin so the 12-row type/colour menu stays inside the
  444 px popup. The layout menu has two disabled section headings and six
  checkable presets: size `Large` (default, `maxHeight 360`), `Medium`
  (`240`) and `Small` (`160`); margin `None` (default, `0` px), `Compact`
  (`12` px) and `Wide` (`32` px). Applet config gains `barcodeSize` (default
  `large`) and `barcodeMargin` (default `none`), passed from `main.qml`
  through `ClipboardMenu.qml` with defaults also set in `KlipperPopup.qml`.
  The `Prison.Barcode` item now sits inside a `layoutBox` anchored with
  `smallSpacing + verticalMargin` on top and the selected margin on the
  other three sides; its width fills the box and its height is capped by the
  active size preset, so `Large` + `None` keeps the exact original
  432x356 page geometry and bitmap pixels. Margins are clamped to the free
  space around the barcode's minimum size so long 1D codes (Code 128, Code 39)
  are not pushed into the "not enough space" placeholder when Wide is picked.
  Unknown/mixed-case config values are trimmed, lower-cased and validated,
  falling back to `large`/`none`; both menus use synchronous single-model
  Instantiators. `scripts/build-clipboard-applet.sh` continues to install and
  `cmp`-check all five edited files including `contents/config/main.xml`.
  The end-to-end test opens the layout menu, picks Medium and Small (pixel
  bounding boxes shrink to 222 and 148 px), returns to Large and picks
  Compact and Wide (296 and 259 px), saves PNGs in Medium, Small and Wide
  (432x240, 432x160, 368x292), verifies the new config keys, proves Wide
  survives leaving/reopening `BarcodePage`, and restores Large + None
  pixel-identically to the QR baseline. `patches/plasma-workspace-xinm-barcode-layout-presets.patch`
  records the BarcodePage/ClipboardMenu/KlipperPopup/main/config edits.
  `BarcodePage` now also offers a custom foreground/background editor: the
  type/colour menu ends with a `Custom colors...` row (13th row), opening a
  modal purple Fluent card inside the page with Foreground/Background
  `#RRGGBB` fields, live colour swatches, a hint/error line, and Swap,
  Cancel and Apply buttons. Inputs are trimmed and validated
  case-insensitively; malformed values or identical foreground/background
  keep the card open with an error and never touch config, while Escape or
  Cancel close only the card without popping BarcodePage. Apply lower-cases
  the pair and writes the existing `barcodeForegroundColor` /
  `barcodeBackgroundColor` keys (no new config key; stored custom pairs go
  through the same normalization and persistence path as presets). The test
  opens the card, cancels with Escape back to the pixel-identical page
  baseline, reopens it, rejects `red` while config stays untouched, enters
  `#FDE68A`/`#1E1B4B`, presses Swap (foreground `#1E1B4B`, background
  `#FDE68A`), applies (exact indigo 35640 / amber 75249 screenshot pixels),
  saves a PNG in the custom palette (432x356, fg_pixels 35640, bg_pixels
  75249, toast 7524, restored 0), proves the custom pair survives leaving
  and reopening BarcodePage (diff 0), and restores Classic pixel-identically
  (diff 0). `patches/plasma-workspace-xinm-barcode-custom-colors.patch`
  records the BarcodePage edit.
  `BarcodePage` now also offers arbitrary custom layout values: the layout
  menu ends with a `Custom layout...` row (9th row) opening a modal purple
  Fluent card with `Max height` (64-360 px) and `Margin` (0-48 px) fields,
  a hint/error line, and Cancel and Apply buttons. Apply requires whole
  numbers in range, writes `barcodeSize=custom` / `barcodeMargin=custom` and
  two new integer applet config keys `barcodeCustomHeight` (default 240) and
  `barcodeCustomMargin` (default 0), threaded from `contents/config/main.xml`
  through `contents/ui/main.qml`, `ClipboardMenu.qml` and `KlipperPopup.qml`.
  Presets and custom axes remain independent (for example Large + custom
  margin), choosing a preset on an axis resets its dormant custom key to the
  default so KConfig drops it, stored custom values are clamped to the same
  bounds, and non-numeric/out-of-range input keeps the card open with an error
  without writing config; Escape or Cancel close only the card. The layout
  menu checks `Custom layout...` whenever either axis is custom, and the
  editor pre-fills the currently effective height/margin. The test opens the
  card, cancels with Escape and then with the Cancel button, rejects height 40
  and margin 99, applies 208 px + 20 px (rendered QR 185x185), checks the four
  config keys, saves a 392x208 PNG through the header toast, proves the custom
  layout survives leaving/reopening BarcodePage, and restores Large + None
  pixel-identically while cleaning all custom layout keys.
  `patches/plasma-workspace-xinm-barcode-custom-layout.patch` records the
  BarcodePage/ClipboardMenu/KlipperPopup/main/config edits.
  The custom layout card now gives live feedback while typing: it is 360x340
  with a scaled `Prison.Barcode` thumbnail (same type, content, colours and
  page geometry, margins included) plus the exact output size and
  Height/Margin readouts. Both fields are validated on every edit, not only
  on Apply: invalid drafts immediately turn the message row red, replace the
  thumbnail with a "Fix the input to preview" hint and show `Invalid input`
  (with `Height -` / `Margin -` readouts) while config stays untouched;
  fixing both fields restores the preview and updates the size readout before
  Apply is pressed. Height still accepts 1-3 decimal digits in 64-360 px and
  margin in 0-48 px (same strict bounds), preview output width is
  `pageWidth - 2*margin` and height is capped by both the requested height
  and the remaining page height, matching the real 432x356 page geometry.
  `BarcodePage` keeps `customLayoutError` for the Apply focus jump while
  showing the live error first, so typing a different invalid value never
  displays a stale message. The test captures the initial preview (`432 ×
  356 px`), proves red error pixels appear for height 40 before Apply is
  clicked, captures the live `392 × 208 px` preview for 208/20 before Apply
  while config still has no custom keys, then applies/saves/persists and
  restores Large + None as in r49. `patches/plasma-workspace-xinm-barcode-layout-live-preview.patch`
  records the BarcodePage edit.
  The custom layout preview frame now also has two draggable purple Fluent
  grips: a 44x12 pill centered on the bottom edge adjusts Max height (drag
  down grows, up shrinks) and a 12x44 pill centered on the right edge adjusts
  Margin (drag left grows, right shrinks). Drag deltas are converted through
  the shared preview scale (168/432 and 124/360 give 0.344444 at 432x360),
  rounded and clamped to the same 64-360 / 0-48 bounds; drags edit only the
  draft fields, clear any stored Apply error, update the live preview/readouts
  and never write config before Apply. Both grips dim to 35% opacity and
  disable while either field is invalid, cancel/escape discards drag changes
  like typed drafts, and the hint reads "Drag, type or arrow keys". The offscreen
  probe covers the drag math (20 px up -> 302, 10 px left -> 29, min/max
  clamps), invalid-input guards and dirty-cancel/reopen behavior; the 444x444
  Xvfb probe performs real pointer drags to 302/29 and applies `custom/custom`
  with `barcodeCustomHeight=302` and `barcodeCustomMargin=29`. The full-run
  test drags both grips before Escape (baseline unchanged, config clean),
  drags then applies (config untouched until Apply, then exact 302/29 keys),
  and restores Large + None pixel-identically with the custom keys removed.
  `patches/plasma-workspace-xinm-barcode-layout-drag-handles.patch` records
  the BarcodePage edit.
  The same grips are keyboard-operable: each is an accessible Slider with
  `activeFocusOnTab` (enabled only while both inputs are valid), a 2 px
  `#C4B5FD` focus ring that reaches the preview frame edge, and spoken
  descriptions including the current value and key hints ("Max height
  handle" / "Margin handle"). Opening the card focuses Max height; Tab moves
  to Margin and then to the height grip and the margin grip. Up/Down nudge
  height by 1 px (Up shrinks), Left/Right nudge margin by 1 px (Left grows),
  and holding Shift changes the step to 10 px; both use the shared 64-360 /
  0-48 clamps, edit only the draft until Apply, and Esc still bubbles from a
  focused grip to close the card. A focused grip that becomes disabled by an
  invalid draft hands focus back to the page. Pressing a grip with the pointer
  focuses that grip directly so pointer-then-arrow-key use needs no Tab. The
  offscreen probe covers the key math and clamping, invalid guards, accessible
  names/descriptions/role and dirty-cancel/Apply; the 444x444 Xvfb probe
  proves Tab-only traversal from the height field (Up/Up/Shift+Up/Down ->
  359/358/348/349, Tab, Left/Left/Shift+Left/Right -> 1/2/12/11), Escape
  discard with config untouched, pointer-focus followed by keys (Up 359,
  Shift+Down clamps 360, Shift+Up 350, Down 351, margin Left 1, Shift+Left
  11), Apply writing custom/351/11, and painted focus rings. The full-run
  test drives only the keyboard (two Tabs, Up/Up/Shift+Up/Down, Tab,
  Left/Left/Shift+Left/Right), captures the focused grip and 349/11 readout
  before Apply while config has no custom keys, asserts custom/349/11 after
  Apply and restores Large + None pixel-identically with the keys removed.
  `patches/plasma-workspace-xinm-barcode-layout-keyboard-grips.patch` records
  the BarcodePage edit.
  The grips also accept coarse keyboard jumps: Page Up raises the numeric
  value by 10 px and Page Down lowers it by 10 px (taller/shorter for height,
  wider/narrower for margin), while Home and End jump to the minimum and
  maximum of the same 64-360 / 0-48 bounds. Shift does not double Page Up or
  Page Down; Tab and Escape remain unaccepted by the grips so focus traversal
  and dirty-discard keep working, and an invalid draft makes the new keys
  no-ops because both handlers guard on `customLayoutInputsValid`. The spoken
  descriptions now mention the coarse keys and both limits. The offscreen
  probe covers the event math (Home/End, Page Up/Page Down +/-10, Shift+arrow,
  clamping and unknown keys ignored), handler edits without touching config,
  and Apply/reopen; the 444x444 Xvfb probe drives Round A keyboard-only from
  360/0 to 350/38 (Page Down/Home/Page Up/End/Page Down, Tab,
  Home/Page Up/End/Page Down), captures the focus ring on the margin grip and
  confirms Escape discards with config untouched and restores page focus;
  Round B reaches Apply with Tab + Space and writes custom/350/10. The
  full-run test repeats the height and margin jump sequence, captures 350/38
  before Apply while config still has no custom keys, asserts custom/350/38
  after Apply and restores Large + None pixel-identically with the keys
  removed. `patches/plasma-workspace-xinm-barcode-layout-keyboard-jumps.patch`
  records the BarcodePage edit.
  Cancelling Clear History now preserves a live search filter:
  `ClipboardMenu.qml`'s header button ran `filter.clear()` unconditionally
  after the blocking `KMessageBox`, so Cancel wiped the typed search even
  though history was kept; it now clears the filter only when
  `clipboardMenu.model.count === 0` (Delete confirmed). `main.qml`'s
  `action_clearHistory` and contextual Clear History use the same count
  guard, and `clearSearchField()` tolerates a lazily-created
  `fullRepresentationItem`. `scripts/build-clipboard-applet.sh` now also
  installs the edited plasmoid `main.qml` and `cmp`-checks it, so a rebuilt
  `libklipperplugin.so` cannot run against a stale shell QML. The test types
  `r23` before opening the Clear Clipboard History dialog, cancels, reopens
  the popup with Ctrl+Alt+K (the modal hides the tray popup in this session),
  and asserts the SearchField clear-X ink count is still 218 (screenshot
  `plasma-tray-clipboard-clear-filter-cancel{,-crop}.png`); Delete then still
  clears history and the filter. `BarcodePage`'s tooltip and placeholder
  strings now say "barcode" instead of "QR code" for all eight supported types
  (`patches/plasma-workspace-xinm-barcode-wording.patch`,
  `patches/plasma-workspace-xinm-clipboard-clear-cancel-filter.patch`).
  Clearing a Clipboard entry in the Edit page and saving used to write an
  empty string into the history, leaving a blank selectable row and clearing
  the clipboard contents. `EditPage.qml` now exposes a trimmed `hasText`
  guard (whitespace-only drafts count as empty too), disables Save and makes
  `saveAndExit()` return early; `HistoryModel::setData()` independently
  rejects empty or whitespace-only text as a second line of defence. The test
  opens row 1's Edit page, selects all and deletes the draft, clicks Save and
  presses Return (both keep the Edit page open with history and clipboard
  contents unchanged), types three spaces and clicks Save again, then presses
  Escape and verifies the two real rows and the clipboard are still intact.
  The selected/current Clipboard row also used to hide its label behind an
  `OpacityMask`, which rendered nothing under the software scene graph, so
  hovering a row or returning from Edit/Save showed the highlight and tool
  buttons with no text. `ClipboardItemDelegate.qml` keeps the label visible
  and reserves horizontal space for the inline tool buttons instead; the test
  measures glyph ink in the left half of the selected row (`text_ink=998`
  versus 474 for the old blank highlight) and saves
  `plasma-tray-clipboard-edit-empty{,-crop}.png` plus the updated
  `plasma-tray-clipboard-edit-saved{,-crop}.png`
  (`patches/plasma-workspace-xinm-clipboard-edit-empty.patch`).
  Editing a Clipboard history row to text that already exists in the history
  used to fail silently: `HistoryModel::setData()` keys entries by the SHA1 of
  their text (`main.uuid`, a PRIMARY KEY), so the `UPDATE` collided with the
  existing duplicate, yet `EditPage.saveAndExit()` ignored the `false` result
  and closed the page, leaving history unchanged while moving the edited
  row's old text to the top and leaving the clipboard on its old value.
  `setData()` now looks up `indexOf(newUuid)` first and merges: it deletes
  the existing duplicate's `main`/`aux` rows directly — not through
  `removeRow()`, whose asynchronous `KIO::del` on the reused content-uuid
  `data/<uuid>/` folder would otherwise delete the folder freshly written by
  `saveToFile()` — adjusts the edited row index when the duplicate was above
  it, rewrites the remaining edited row in the database and in `m_items` to
  the new uuid/text, and emits `dataChanged` for the adjusted row so EditPage
  reads back the new `modelData.uuid` and moves it to top. The duplicate's
  data folder is intentionally retained and overwritten with the edited text.
  Editing either the lower or the upper duplicate now collapses history to
  one entry with the edited text and copies it to the clipboard
  (`patches/plasma-workspace-xinm-clipboard-duplicate-edit-merge.patch`).
  The test seeds `XinM Clipboard r31 alpha` and `XinM Clipboard r31 beta`,
  edits row 2 to `beta` and saves, verifies Klipper D-Bus history is exactly
  `['XinM Clipboard r31 beta']`, clipboard contents are that text, the popup
  stays open with a visible selected row (`text_ink=865`; the selected row's
  highlight and tools produce `bands=3`/`top_width=407`, so row count relies
  on the exact D-Bus history assertion), Klipper's
  `data/<beta-uuid>/<beta-uuid>` file still contains `beta`, then clears
  history and clipboard, with screenshots
  `plasma-tray-clipboard-edit-merge{,-crop}.png`.
  The duplicate merge is now one SQLite transaction covering the duplicate
  `main`/`aux` deletion, the edited row's `UPDATE` and its `aux` re-insert;
  the model row removal and data-folder operations happen only after that
  transaction commits. An UPDATE failure therefore rolls back the duplicate
  deletion instead of losing an existing history entry. `TransactionGuard`'s
  destructor also returns immediately after `rollback()` rather than calling
  `commit()` on a rolled-back transaction. The automated test now edits the
  top row (`beta`) into the lower `alpha` text (covering the
  `duplicateRow < row` index adjustment and asserting the old beta data
  folder is removed), then installs a temporary SQLite `BEFORE UPDATE` trigger
  that aborts the merge's UPDATE: both entries and both data files must
  survive (`db_count=2`) before the trigger is dropped; screenshots are
  `plasma-tray-clipboard-edit-merge-reverse{,-crop}.png` and
  `plasma-tray-clipboard-edit-merge-rollback{,-crop}.png`.
  Saving an edit is now a checked model operation instead of a fire-and-forget
  QML role write: `DeclarativeHistoryModel.edit(uuid, text)` returns false
  when `HistoryModel::setData()` rejects or rolls back the edit (unchanged
  text is treated as an applied save and still moves the row to the top; on
  success the row with the new text-hash uuid is moved to the top so the
  clipboard follows). `EditPage.saveAndExit()` only pops the page when
  `edit()` returns true. On failure it keeps EditPage open, shows a red
  `Kirigami.Theme.negativeTextColor` label "Could not save changes. Clipboard
  history was left unchanged." above the Save/Cancel row, returns keyboard
  focus to the text area at the draft end, and clears the message as soon as
  the text changes. The rollback test now expects EditPage to stay open with
  the error label visible (~789 red-dominant pixels), history order
  `[beta, alpha]` and clipboard `beta` unchanged, and both database rows and
  data files intact; replacing the draft with `XinM Clipboard r33 retry gamma`
  and pressing Save again while the trigger is still installed succeeds
  (`[gamma, beta]`, clipboard gamma, gamma data written, old alpha data folder
  removed). Re-opening EditPage and saving gamma unchanged still closes the
  page with zero error pixels and leaves history/clipboard untouched.
  Screenshots: `plasma-tray-clipboard-edit-merge-rollback{,-crop}.png` (error
  state) and `plasma-tray-clipboard-edit-merge-retry{,-crop}.png`
  (`patches/plasma-workspace-xinm-clipboard-save-failure.patch`).
  Copying a history row or saving an edit used to leave the real X11
  clipboard empty: `HistoryModel` writes payloads under its database folder
  (honouring `KLIPPER_DATABASE`), while `DatabaseRecordToMimeDataJob` read
  `~/.local/share/klipper/data/...`. The test only checked Klipper's D-Bus
  `getClipboardContents()`, which returns history row 0 rather than the
  actual clipboard, so the bug stayed hidden. The job now resolves the data
  folder from the live `klipper` `QSqlDatabase` path, logs and skips missing
  payload files, and refuses to overwrite the clipboard with empty
  `QMimeData` when no formats load. `HistoryModel::moveToTop(row 0)` also
  emits `changed(true)` now, so clicking the already-top row or saving an
  unchanged EditPage entry refreshes the real clipboard and `last_used_time`
  instead of returning silently. `scripts/clipboard-seed-secret.py` owns the
  clipboard with `x-kde-passwordManagerHint=secret` (which Klipper ignores)
  so the test can check with `xclip -o` that row 2 click, top-row click,
  unchanged Save and edit Save all put the expected text into both
  CLIPBOARD and PRIMARY (`patches/plasma-workspace-xinm-clipboard-x11-data-path.patch`).
  Clipboard list keyboard shortcuts no longer corrupt the search filter: with
  the list focused, Ctrl+C / Ctrl+A used to forward Qt's control characters
  into the literal search filter and hide every row, and Escape only cleared
  that invisible filter instead of closing the popup. `forwardToFilter()` now
  handles Ctrl+V paste first, ignores Ctrl/Alt/Meta combinations and rejects
  non-printable key text (`patches/plasma-workspace-xinm-clipboard-shortcut-filter.patch`).
  The test checks Ctrl+C and Ctrl+A leave the selected-row screenshot
  pixel-identical, a single Escape closes the popup, and Ctrl+V still pastes
  into the filter (one matching row), Escape restores both rows, and a second
  Escape closes the popup.
  Icon-only Clipboard controls no longer register invisible automatic
  Alt+letter shortcuts: `PlasmaComponents3.ToolButton` enables Kirigami's
  `MnemonicData`, which assigned Alt+F to "Remove from history". After
  `EditPage` closed and the popup was reopened with keyboard focus left on a
  row delegate, pressing Alt+F silently deleted the selected history entry and
  switched the clipboard to the next row. `DelegateToolButtons.qml` (row
  tools) and `ClipboardMenu.qml`'s Clear History button now set
  `Kirigami.MnemonicData.enabled: false`; `main.qml`'s `onExpandedChanged`
  resets keyboard focus to `menu.filter` via `Qt.callLater` when the menu is
  expanded and not editing. `ClipboardMenu.onRemove` also clears
  `currentIndex` and sets `resetSelectionAfterRemove`; the ListView
  `HoverHandler` clears that flag once the pointer leaves, debounced by a
  200 ms `Timer` so the transient `hovered=false` event emitted while
  `model.remove()` replaces delegates cannot re-enable hover selection and
  select the row that slides under the idle pointer (the timer also releases
  the guard for keyboard deletions when the pointer is outside the list), and
  `ClipboardItemDelegate.qml`'s hover-selection binding stays paused while it
  is set. Without that guard the row that moves under the idle mouse pointer
  after a deletion becomes current/highlighted with its inline tools when the
  pointer leaves (breaking the existing one-unselected-row removal and
  filtered-search pixel checks). The test edits row 2 (`alpha`) and saves
  unchanged, presses Alt+F both in the still-open popup and after
  closing/reopening it with Down on the top row (history `[alpha, beta]` and
  clipboard/primary stay intact), types `z` to reach the No matches
  placeholder with the clear X visible, and checks Escape clears the filter
  without closing the popup, then a second Escape closes it. Screenshots:
  `plasma-tray-clipboard-mnemonic-edit{,-crop}.png`,
  `plasma-tray-clipboard-mnemonic-altf{,-crop}.png`,
  `plasma-tray-clipboard-mnemonic-filter{,-crop}.png`, and
  `plasma-tray-clipboard-mnemonic-reopen{,-crop}.png`
  (`patches/plasma-workspace-xinm-clipboard-mnemonic-focus.patch`).
  The dark purple System Tray Settings pages no longer show Breeze's
  hard-coded `#232629` silhouettes for About (`user`, `mail-sent`, `globe`)
  and Entries (`input-keyboard` for Keyboard Layout, `input-keyboard-virtual`
  for Input Method). The tracked XinM theme now ships light lavender/white
  Fluent overrides under `assets/icons/XinM/scalable/actions` and
  `scalable/devices` (with `-symbolic` copies and a `scalable/devices`
  section in `index.theme`), and `scripts/install-xinm-icons.sh` syncs them
  into the prefix and refreshes the icon caches; `run-xinm-plasma-xvfb.sh`
  invokes it before every session so a fresh host prefix cannot lose the
  overrides. `scripts/tray-settings-dialog-test.sh` asserts >=25 bright
  pixels in each of the four icon regions (the old dark icons measured 0)
  while `about_targets` finds the About mail button for either a dark or a
  light icon.
  `PlasmoidPopupsContainer.qml`'s heading/footer merge bindings now null-guard
  `activeApplet.fullRepresentationItem.header/footer`; closing the new pushed
  pages exposed `TypeError: Cannot read property 'visible' of null` in the
  QML audit (`patches/plasma-workspace-xinm-systemtray-popups-null-guard.patch`).
  Right-click menus on the panel needed a piece that had never been built:
  `scripts/build-containmentactions.sh` compiles and installs the six
  plasma-workspace containmentactions plug-ins (`org.kde.contextmenu` and
  friends) into `lib/x86_64-linux-gnu/plugins/plasma/containmentactions`;
  without them a right click on the tray expander or an empty panel area
  showed no menu at all. Opening the Entries page used to freeze the whole
  shell inside `access()`: with a stale `icon-theme.cache` QIconLoader walked
  every directory listed in `index.theme` (hicolor listed 649, the prefix had
  6) for each SNI item whose iconName is not a theme icon. The rewritten
  `scripts/refresh-icon-cache.sh` first drops index.theme entries with no
  directory behind them and then rebuilds the caches, and
  `run-xinm-plasma-xvfb.sh` runs it every session;
  `scripts/tray-settings-dialog-test.sh` then drives the whole path end to end
  (see the scripts list below).
  Right clicks on an SNI item with a DBusMenu did not open anything:
  `SystemTray::showStatusNotifierContextMenu` took a `KJob*`, a type QML cannot
  marshal here, so QML saw no such method (`TypeError: Property
  'showStatusNotifierContextMenu' ... is not a function`). The parameter is a
  `QObject*` now and is cast internally
  (`patches/plasma-workspace-xinm-systemtray-context-menu.patch`);
  `scripts/tray-context-menu-test.sh` right-clicks the SNI probe and requires a
  new popup window.
  A `ContextMenu` job can outlive the tray delegate that started it: the model
  rebuilds its items whenever a StatusNotifierItem comes or goes, and the late
  `job.finished` callback then resolved the attached `Plasmoid` property to the
  bare type object, logging `TypeError: Property
  'showStatusNotifierContextMenu' ... is not a function` long after the tray
  test. The delegate now resolves its containment once (`trayPlasmoid`) and
  drops callbacks whose icon is gone; the `Activate` libappindicator fallback
  got the same null check
  (`patches/plasma-workspace-xinm-systemtray-stale-job.patch`). The session
  script audits the whole `plasmashell` log at the end and writes
  `/tmp/xinm-qml-audit.txt` instead of only grepping inside a test window;
the audit counts `TypeError`, `ReferenceError`, `SyntaxError`, `Binding loop
detected`, duplicate property assignments and desktop-containment load errors.
- The expander popup no longer sits in a fixed 24x24 gridUnit square. Upstream
  pins `ExpandedRepresentation.qml` to `gridUnit * 24` in both directions and
  `HiddenItemsView` always splits its width in two, so a single hidden entry
  (the Notifications applet is the common case) was a 444x452 board with one
  row in it. The hidden-items page is now sized from the grid: one column and
  a full-width row when a single entry is hidden, two columns otherwise
  (`rows = ceil(count / columns)`), width `max(trayHeading.implicitWidth,
  columns * gridUnit * 9)`, height `trayHeading.implicitHeight + spacing +
  topMargin + rows * delegateHeight`, clamped to the 24 gridUnit ceiling.
  Both `Layout.minimum*` and the root `implicit*` carry that size: the minimum
  keeps the grid from ever being clipped (also when `AppletPopup` restores a
  saved `popupWidth`/`popupHeight` from the applet config), the implicit size
  lets `updateSize()` shrink the popup again when items go away. Applet pages
  (`systemTrayState.activeApplet`) keep the upstream square
  (`patches/plasma-workspace-xinm-systemtray-compact-expander.patch`). The
  session measurement is 286x128 instead of 444x452; `tray-expander-test.sh`
  fails on `popup-not-compact` when the popup exceeds 400x240 or is smaller
  than 60x60, and its open-detection threshold dropped from 2000 to 1200
  changed pixels because the compact popup's surface is close to the
  wallpaper colour. The same test then runs a multi-entry pass with three
  Passive StatusNotifierItems from `xinm-sni-passive-probe` (plus the
  Notifications applet = 4 entries, a 2x2 grid): the popup has to grow past
  the single-entry 286x128 (`multi-popup-did-not-grow`), stay inside
  400x240, show the heading plus two light-glyph rows (`multi-popup-missing-rows`)
  and leave bottom margin below the last row (`multi-popup-row-clipped`).
  That pass caught a real bug: `HiddenItemsView.qml` took its `itemCount`
  from `model.count` (KItemModels `KSortFilterProxyModel.count`), which stayed
  at 1 while the GridView already held four delegates, so
  `ExpandedRepresentation.hiddenRows` kept sizing the popup for one row and
  the second row was clipped behind a scroll bar. `itemCount` now reads the
  GridView's own `hiddenTasks.count` (1->2->3->4 in lockstep with the model);
  the multi pass measures 338x136 with three light bands instead of 338x128
  clipped (`patches/plasma-workspace-xinm-systemtray-compact-expander.patch`).
  A third pass in the same script clicks the Notifications row in the hidden
  grid and checks the applet page: the popup has to grow back to the upstream
  432x432 content (444x444 window), the heading has to switch from `Status and
  Notifications` to the applet title with the go-previous button on its left
  (heading light clusters >=4, leftmost cluster <=14 px wide, title cluster
  >=60 px), and the page has to draw light ink on the dark surface
  (`applet-page-not-full-size`, `applet-page-title-not-switched`,
  `applet-page-uses-dark-ink`). The back button is then clicked and the popup
  has to be compact again (60..400 x 60..240, two light bands); on return the
  first row carries Plasma's `#A855F7` focus highlight, so that check uses
  geometry/content instead of pixel equality with the freshly-opened popup.
  Closing from there with the chevron has to restore the desktop
  (`applet-popup-wont-close`). The 286x128 single-entry diff box includes a
  sliver of the chevron's hover tooltip; the popup border itself is 263x120,
  which is also the returned size (`applet_back_popup_size`), so a popup that
  failed to shrink would fail `applet-back-not-compact`.
  A fourth pass (notify during applet page) delivers a real notification over
  `org.freedesktop.Notifications` while the Notifications page is open. Two
  libnotificationmanager facts shape it: the shipped `plasmanotifyrc`
  blacklists `@other` from history (`ShowInHistory=false`), and
  `NotificationFilterProxyModel` maps every non-configurable notification (no
  `desktop-entry` hint) to that fake category - such a toast never enters
  `historyModel` and `unreadNotificationsCount` stays 0, so the pass sends
  `desktop-entry=org.kde.konsole`. With it the toast takes keyboard focus and
  the tray's AppletPopup (`hideOnWindowDeactivate: !pin`) closes itself; the
  Notifications applet collapses, its `onExpandedChanged(false)` resets
  `historyModel.lastRead` to now and `activeApplet` is cleared, so the page
  never outlives its hidden-list row in the default, unpinned tray. The pass
  asserts: toast visible with the applet page gone (heading clusters < 4),
  desktop back at the pre-open baseline once the 4 s toast expires (pointer
  parked away first - hovering marks the notification read and stops its
  timer), and the expander opening the compact 286x128-bbox popup again and
  closing it (`notify-not-showing`, `applet-page-still-open-on-toast`,
  `notify-desktop-not-restored`, `notify-page-still-visible`,
  `expander-dead-after-toast`, `expander-not-compact-after-toast`,
  `notify-expander-wont-close-again`). For the case the toast path does not
  reach (hidden list empties while an applet page stays open, e.g. pinned
  popup or a hidden SNI item turning Active), `ExpandedRepresentation.qml` no
  longer requires `hiddenLayout.itemCount > 0` for `backButton.visible` and
  makes the button close the popup (`systemTrayState.expanded = false`) when
  the hidden list is empty instead of showing an empty board.
- The dark purple palette reaches every toolkit layer through
  `scripts/xinm-write-kdeglobals.sh`, which expands the chosen `.colors` file
  into the session `kdeglobals`. Two different readers need two different
  things: Qt's built-in `QKdeTheme` (the plasma-integration platform theme
  plug-in is not installed here) and `KColorScheme` read explicit
  `[Colors:*]` sections, while `KColorSchemeManager` - which KColorScheme, the
  Breeze QStyle and KIconThemes' symbolic recolouring all consult - only reads
  `[UiSettings] ColorScheme=<[General] Name of the .colors file>` and from
  that activates `share/color-schemes/<file>.colors` via
  `KDE_COLOR_SCHEME_PATH`. With only `ColorScheme=<id>` in `[General]` every
  one of them fell back to BreezeLight: black headings and icons on `#2B1450`,
  white QMenu surfaces. `assets/icons/XinM/index.theme` also carries
  `FollowsColorScheme=true` (like breeze/breeze-dark) so
  `KDE::icon(name, KIconColors)` re-tints `-symbolic` icons; without it the
  tray and heading icons stay `#232629`. `tray-expander-test.sh` now fails on
  `popup_dark_ink_pixels` (ink on the popup surface) and
  `tray-context-menu-test.sh` fails on `menu_light_pixels`
  (`status=menu-open-but-light-surface`).
- The desktop containment no longer logs a Layout binding loop. `main.qml`
  bound `Layout.minimum*`/`preferred*` inline, so the layout queried them
  while the full representation was still being built; `preferredWidth()`
  then read `fullRepresentationItem.folderViewLayer` back (undefined at that
  point) and Qt reported `Binding loop detected for property "minimumWidth"`
  on every start. The hints are now installed from the existing
  `Component.onCompleted` with `Qt.callLater` + `Qt.binding` (the same shape
  upstream master uses,
  `patches/plasma-desktop-xinm-desktopcontainment-layout-hints.patch`), and
  the helpers tolerate a loader that does not exist yet. Porting it naively -
  adding a second `Component.onCompleted` to the same object - makes QML
  reject the applet with `Property value set multiple times`, which shows up
  as the red "error loading Folder View" page instead of a TypeError; the
  session audit therefore also counts `propertyredefined` and
  `desktoploaderror` (containment only) besides TypeError, ReferenceError and
  `Binding loop detected`.
- The session keeps its own config directory. `run-xinm-plasma-xvfb.sh` used
  to honour an ambient `XDG_CONFIG_HOME`; on this host that is `~/.config`,
  whose `kglobalshortcutsrc` carries a khotkeys "Launch Konsole" entry
  (`Ctrl+Alt+T`, default `none`). The khotkeys service does not exist in this
  port, but its shortcut still claimed the key first, so Konsole's own
  `X-KDE-Shortcuts=Ctrl+Alt+T` was registered with an empty key list
  (`allShortcutInfos` showed `keys=[] default=[201326676]`) and the
  combination did nothing. The session now uses `XINM_SESSION_CONFIG_HOME`
  (defaults to the run directory) and ignores the ambient variable, so each
  run starts from a reproducible shortcut database. The session also writes
  the purple wallpaper to every `desktops()` containment and re-applies it
  after the panel is created: the first Plasma layout can expose a placeholder
  containment before the visible desktop, so writing only `desktops()[0]`
  intermittently left the desktop black and made the tray expander palette
  guard count background pixels as dark ink. The kglobalaccel pass
  presses `Ctrl+Alt+T`, waits for a real `xmterm` window
  (`status=shortcut-launched`), screenshots it as
  `plasma-konsole-shortcut.png`, then closes it (`close=ok`) before the
  Konsole render pass opens its own window.
- The system-level shortcuts of the `plasmashell` component work without a
  KWin now. `activate application launcher` is registered as
  `[16777250, 150994992]` (`Qt::Key_Meta`, `Alt+F1`) and `show dashboard` as
  `[83886139]` (`Ctrl+F12`), but `ShellCorona::activateLauncherMenu()` - the
  handler behind Meta / Alt+F1 - first asked `org.kde.KWin /KWin
  activeOutputName()` over D-Bus and only called the real
  `activateLauncherMenu(screenName)` when that reply was valid. This port
  does not run KWin, so the call failed (`ServiceUnknown`), the error branch
  was empty and the request was silently dropped: pressing Meta or Alt+F1
  left kickoff closed (`kickoff_surface_pixels=0`). The same file already
  had the right fallback for an unknown screen name -
  `activateLauncherMenu(QString())`, which walks every panel containment for
  an applet whose `X-Plasma-Provides` contains
  `org.kde.plasma.launchermenu` (kickoff does) and emits `activated()`, which
  `PlasmoidItem` turns into `setExpanded(true)` - so the reply-error branch
  now calls it
  (`patches/plasma-workspace-xinm-shellcorona-launcher-fallback.patch`).
  The session's kglobalaccel pass records the two shortcut infos,
  `kwin_owner`, and presses `Super_L` (the keysym a physical Meta/Windows key
  sends; xdotool's `Meta_L` keysym is not mapped to `Qt::Key_Meta` and never
  triggers): the kickoff surface has to cover the menu rectangle
  (`meta_launcher_surface=yes pixels=254919`), is screenshotted as
  `plasma-meta-launcher.png`, and Escape has to close it again
  (`meta_close_pixels=0`). `Ctrl+F12` reaches
  `KWindowSystem::setShowingDesktop()`, which sends a `_NET_SHOWING_DESKTOP`
  ClientMessage to the root window. There is no window manager here to
  honour it (`_NET_SUPPORTING_WM_CHECK` is not set), so the pass watches the
  wire with `scripts/xinm-root-message-watch.py --match _NET_SHOWING_DESKTOP`
  and requires `watch-match _NET_SHOWING_DESKTOP data=[1, 0, 0, 0, 0]` plus
  `show_desktop_status=client-message-seen`; without python-xlib it logs
  `show_desktop_status=skipped reason=no-python-xlib` instead of silently
  producing no result (`check-session-deps.sh` reports the missing module).
- Target XinM framebuffer/input/threads are **not wired**. Dolphin, Kate and
  KWin are **not built or started**. KCharSelect, KCalc and Konsole are real
  application renders, and the Plasma shell (panel + kickoff + KRunner +
  system tray) starts under Xvfb with software rendering.
- Do not describe this as "KDE ported"; the acceptance bar is a running
  Plasma session.
- The Linux ABI route (running unmodified KDE binaries) is explicitly not used
  here.

Build workarounds are captured in `patches/`. `scripts/build-kf6-desktop.sh`
builds the framework layer; `scripts/build-kf6-konsole-deps.sh` adds the extra
frameworks Konsole needs, in four concurrent waves; `scripts/build-kcharselect.sh`,
`scripts/build-kcalc.sh` and `scripts/build-konsole.sh` build the applications
(Konsole installs `xmterm`, its libraries, `konsolepart` and the two
konsoleplugins; `BUILD_DIR` defaults to `/tmp/konsole-build` and `SRC` accepts
a local-disk checkout because the FUSE workspace makes the ninja run ~70x
slower); `scripts/build-konsole-part-probe.sh` builds
`xinm-konsole-part-probe`, which loads `konsolepart` in a QMainWindow and
drives it through `TerminalInterface`; `scripts/refresh-icon-cache.sh`
prunes index.theme entries that have no directory on disk and rebuilds the
icon-theme caches that keep QIconLoader / KIconLoader off the slow directory
scan (`run-xinm-plasma-xvfb.sh` runs it once per session);
`scripts/build-containmentactions.sh` builds and installs the six
plasma/containmentactions plug-ins behind the panel context menu;
`scripts/build-systemtray.sh` builds the tray applets and watcher, and
`scripts/build-sni-test.sh` builds the StatusNotifierItem test client;
`scripts/build-clipboard-applet.sh` builds and installs the private Clipboard
QML module (`org.kde.plasma.private.clipboard`) and `libklipper`;
`scripts/build-prison.sh` rebuilds/installs `third_party/prison` v6.9.0 with
`HAVE_DMTX=1` and `HAVE_ZXING=1` (needs host `libdmtx-dev`, `libqrencode-dev`
and `libzxingcore-dev`, runtime `libdmtx0b`/`libqrencode4`/`libzxingcore1`)
so the Clipboard Barcode page can render real Data Matrix, PDF417 and EAN-13
codes instead of silently keeping the old QR image;
`scripts/build-sni-passive-probe.sh` builds `xinm-sni-passive-probe`, the
same idea but with a selectable `--status passive` (KStatusNotifierItem's
D-Bus `Status` is read-only, so a Passive item has to set the state in its
own process) and `--count`/`--id-prefix`/`--title-prefix`, used by the
expander test's multi-entry pass;
`scripts/build-kglobalaccel.sh` builds the global-shortcut daemon and now
verifies that the installed `KGlobalAccelDXcb.so` still carries its
`{"platforms":["xcb"]}` metadata: a plug-in without it makes the daemon log
`Could not find any platform plugin` and turns every shortcut, Alt+Space
included, into a silent no-op;
`scripts/build-krunner.sh` builds milou and KRunner plus ten Plasma runner
plug-ins: Applications (`services`), Command Line (`shell`), Places, Bookmarks,
Desktop Sessions, Calculator, Locations, Recent Files, Web Search Keywords and
Help Runner (`helprunner`). Calculator needs host `libqalculate-dev` at build
time and `libqalculate22` at runtime (`check-session-deps.sh` scans
`calculator.so` and `helprunner.so` with `ldd` and maps `libqalculate.so.22` to
the package); `krunner_webshortcuts` links `libkworkspace`, whose reset-host
build also needs `libwayland-dev`, `libwayland-bin`, `libxcb-util-dev` and
`libxcb-randr0-dev`. `krunner_kill` is deliberately not built: its process-list
scan blocks single-runner queries on this unprivileged test host and running a
match sends a real signal. Help Runner has two XinM patches. Upstream `match()`
removed the `help`/`?` trigger word but left the separating space behind, so
`help calculator` became ` calculator` and matched no runner;
`patches/plasma-workspace-xinm-helprunner-query-trim.patch` trims/collapses the
remaining query before runner id/name matching. Upstream `setTriggerWords({
"help", "?" })` also builds `^help|?`, which matched `helpful` and any query
containing `?` anywhere; `patches/plasma-workspace-xinm-helprunner-trigger-boundary.patch`
replaces it with `^(?:help(?:\s+|$)|\?)` (localized trigger escaped), keeping
`help <runner>` and the `?<runner>` completion form while leaving `calculator?`
to the normal runners. When `help <unknown>` matches no runner, Help Runner now
returns one high-relevance hint row whose Return activation rewrites the query
to `help` instead of silently showing an empty list. The Xvfb session's
Alt+Space pass checks the installed plug-in list and then drives the new
runners over `org.kde.krunner.App`: `2+2` shows a Calculator result and Return
followed by Ctrl+A/Ctrl+C yields `4` on the X11 clipboard; the Locations query
`/home/user` hands `file:///home/user` to the logging `xdg-open`; `wiki plasma`
shows the Web Search Keywords result; global `help calculator` shows the
Calculator syntax rows with a window height of at least 100 px; Return on
`help places` replaces the query with `places`, and `?places` does the same via
the no-space completion form; `help zzz` shows the unknown hint and Return
rewrites the query to `help` (the window grows to the overview height);
`calculator?` stays at the web-fallback height below 150 px instead of opening
the Calculator help panel (verified via the X11 clipboard and window geometry;
screenshots `plasma-krunner-calc.png`, `plasma-krunner-locations.png`,
`plasma-krunner-webshortcuts.png`, `plasma-krunner-help.png`,
`plasma-krunner-help-unknown.png`, `plasma-krunner-help-question.png`); missing
results are fatal (`krunner-validation=ok` is appended to
`/tmp/xinm-krunner.txt`);
`scripts/build-xembedsniproxy.sh` builds the legacy XEmbed bridge and
`scripts/build-xembed-probe.sh` builds its Xlib test client;
`scripts/xembed-tray-actions-test.sh` verifies tray-to-client activation,
middle click, context menu and scrolling;
`scripts/tray-expander-test.sh` clicks the tray expander (located from the clock
glyphs, since the chevron is drawn in the panel foreground colour) and requires
a real popup to appear above the panel and to close again on a second click;
it then clicks the Notifications row to open the applet page (444x444 with
back/title/configure/pin heading, light ink) and clicks the back button to
return to the compact hidden list (263x120, first row focus-highlighted);
a notify pass then re-opens that page, sends a real notification over
`org.freedesktop.Notifications` (with a `desktop-entry` hint so it is not
filtered as `@other`), requires the toast to dismiss the tray popup, the toast
to expire back to the clean baseline, and the expander to open and close the
compact popup again afterwards;
it then repeats the check with three Passive SNI probes registered so the
expander shows a 2x2 hidden-items grid and has to grow vertically;
`scripts/tray-settings-dialog-test.sh` right-clicks the expander, clicks the
first menu row ("Configure System Tray..."), requires the `System Tray
Settings` window and its General page, then clicks the "Entries" category and
requires the page to switch within 15 s while plasmashell keeps answering
`PlasmaShell.evaluateScript` and logs no `KSortFilterProxyModel`
binding-loop warning; it then ticks "Always show all entries" and presses
Apply, polling the `org.kde.plasma.private.systemtray` containment's `[General]`
group in plasma-org.kde.plasma.desktop-appletsrc until `showAllItems` reads
`true` (the write lands asynchronously after the click), requires the
Notifications bell to move from the hidden popup onto the panel strip, then
unticks, applies again and requires the key to disappear (`false`/`unset`) and
the panel to return to the baseline; it also visits the Keyboard Shortcuts and
About pages (each must repaint to a non-blank page and the About page's hidden
Apply/Cancel must come back after returning to Entries). On Keyboard Shortcuts
it clicks the KeySequenceItem button (the recorder takes an active X keyboard
grab through `QWindow::setKeyboardGrabEnabled`, so synthetic key events reach
the dialog without a window manager), types `Ctrl+Alt+K`, requires the button
row to change and Apply to become enabled, then presses Apply and polls
`kglobalshortcutsrc` for `[plasmashell] activate widget 6=Ctrl+Alt+K` and
`org.kde.kglobalaccel /component/plasmashell` for the numeric key
`201326667` (`Qt::CTRL | Qt::ALT | Qt::Key_K`); clicking the clear button
(relocated from the recorded frame because the wider button pushes it right)
and Apply again must write `activate widget 6=none` and release the key
(`keys=[0]`). The session makes sure `org.kde.kglobalaccel` already owns its
bus name before the tray tests (dbus-daemon auto-activates kglobalacceld at
startup; the script falls back to starting it and waits for the name), and
the later KRunner pass reuses that daemon. Finally it clicks Cancel and
requires the desktop back at the baseline screenshot;
then it exercises the OK button: reopening the dialog via right click ->
expander menu -> "Configure System Tray...", Entries, ticking the checkbox and
clicking OK must both close the dialog (no "Apply Settings?" prompt, because
`acceptAction` saves and disables Apply before `configDialog.close()` checks
`closing()`) and write `showAllItems=true`, moving the Notifications bell onto
the panel; reopening, unticking and clicking OK must write the key back out
and restore the panel and the whole desktop to the baseline (dialog region of
the reopened General and Entries pages is compared against the first pass);
after returning to the baseline it exercises the two shortcut conflict prompts:
recording `Ctrl+C` opens the frameless 602x90 `KMessageDialog` saying the
combination is also used for the standard action "Copy"; the prompt has no
caption, so the script locates it as the new visible window of the plasmashell
process (`xdotool search --onlyvisible --pid`), scans the bottom button band of
a root screenshot for the Continue/Cancel blocks and clicks Cancel - the
prompt must close while the button row, Apply sensitivity, the settings dialog
and `kglobalshortcutsrc` stay at baseline; recording `Ctrl+C` again and
clicking Continue must update the row to `Ctrl+C`, enable Apply, and Apply
must write `activate widget 6=Ctrl+C` and register key `67108931`
(`Qt::CTRL | Qt::Key_C`) in kglobalaccel, with clear + Apply restoring `none`,
`keys=[0]` and the baseline page; finally recording `Ctrl+F12` opens the
"Found Conflict" prompt for plasmashell's own "Show Desktop" action and
Cancel must leave `activate widget 6=none` and kglobalaccel `keys=[0]`
untouched; the About page items are clicked as well: the website UrlButton,
the author mail ToolButton and "Report a Bug..." each go through
`Qt.openUrlExternally()` and must hand their exact URL
(`https://www.kde.org/plasma-desktop`, `mailto:mart@kde.org`, the applet's
`BugReportUrl`) to `xdg-open` - `run-xinm-plasma-xvfb.sh` prepends a logging
`xdg-open` to PATH (the headless session has no browser) that records argv in
`/tmp/xinm-xdg-open.log` - while the dialog and the About page stay pixel
identical; the license LinkButton ("GPL-2.0+") opens a Kirigami OverlaySheet
inside the dialog window (30% dim overlay over the whole dialog plus a
450x486 card painted undimmed on top). The card takes the dialog's Window
color set (`Kirigami.Theme.colorSet: Kirigami.Theme.Window` on the sheet,
`patches/plasma-desktop-xinm-about-license-sheet-theme.patch` applied after
the focus patch), so instead of the template's `View`-gray `#1a1c1e` it is
the XinM deep purple `#2B1450` with white GPL v2 text and a 1 px light
border; the script asserts the purple card body pixel count (`186211 px`),
that `View`-gray card pixels are gone (`106 px` stray), and that the 30% dim
overlay paints the Window background `(30,14,56)` around the card
(`96264 px`). The mouse wheel over the card scrolls the long GPL text (the
ScrollView inside the sheet) while the card stays in place; Escape must
dismiss only the sheet and restore the page (upstream about-plugin had no
keyboard focus on the sheet, so the key bubbled to `AppletConfiguration`'s
`Keys.onEscapePressed` and ran `cancelAction`, closing the whole settings
dialog; fixed by `focus: true` on the sheet,
`patches/plasma-desktop-xinm-about-license-sheet-focus.patch`); the sheet's
own header close button (rose `#DA4453` negative icon, located by colour in
the top-right corner of the purple card body, `1162,337`) and a click on
the dimmed area outside the card (`630,300`, the template's sheetHandler
MouseArea closes on release) must both dismiss the sheet with the dialog
staying open and the About page restored;
it then checks multi-key sequences and modifier-only shortcuts on the same
page: recording `Ctrl+K, Ctrl+L` (two chords inside KKeySequenceRecorder's
600 ms idle window) must show the two-chord text, enable Apply and raise no
conflict dialog; Apply stores it as one escaped KConfig list item - the file
holds `activate widget 6=Ctrl+K\\, Ctrl+L` (list escaping `\,` plus the ini
layer's `\\`; the script reads it back through ini unescape + list split,
after r17a showed a naive first-comma split gives `Ctrl+K\`) - and
kglobalaccel reports key `67108939` (`Qt::CTRL | Qt::Key_K`; D-Bus
`KGlobalShortcutInfo` only serialises the first chord). Real key presses are
watched with `gdbus monitor --session --dest org.kde.kglobalaccel`: `Ctrl+K`
alone must emit no `Component.globalShortcutPressed` for `activate widget 6`
and `Ctrl+L` completing the sequence must emit exactly one; clear + Apply
reverts config, keys and page pixels and the same chord pair no longer
triggers. Recording `Ctrl+Alt` (both modifiers held, then released within
the recorder's 200 ms threshold; `modifierOnlyAllowed` comes from
ConfigurationShortcuts) must save `activate widget 6=Ctrl+Alt` and register
key `83886115` (`Qt::CTRL | Qt::ALT | Qt::Key_Alt`); the xcb backend
deliberately refuses to XGrab modifier-only keys ("don't grab modifier only
keys"), so the release is observed through its XRecord context and must emit
one `globalShortcutPressed` for `activate widget 6`, with clear + Apply
removing the registration and the release staying silent afterwards;
recording `Ctrl+F12` once more and clicking Continue in that "Found
Conflict" prompt reassigns the shortcut: `KeySequenceValidator::accept()`
-> `finished(Ctrl+F12)` -> `KeySequenceHelper::updateKeySequence()` calls
`KGlobalAccel::stealShortcutSystemwide(Ctrl+F12)` before Apply, which
strips the active key from plasmashell's own "show dashboard" action -
the script polls `kglobalshortcutsrc` for
`show dashboard=none,Ctrl+F12,Show Desktop` and `allShortcutInfos` for
`show dashboard keys=[0]` while `activate widget 6` is still `none`; the
dialog row then shows `Ctrl+F12` and Apply becomes enabled. Apply writes
`activate widget 6=Ctrl+F12` and registers key `83886139`
(`Qt::CTRL | Qt::Key_F12`); under `gdbus monitor` a real `Ctrl+F12` press
must emit exactly one `globalShortcutPressed` for `activate widget 6` and
none for `show dashboard`. Clear + Apply returns the applet to `none` and
a `Ctrl+F12` press is then silent for both actions; the script restores
"show dashboard" to `Ctrl+F12` through
`org.kde.KGlobalAccel.setForeignShortcutKeys` (`a(ai)` argument
`[([83886139, 0, 0, 0],)]`), polls `show dashboard=Ctrl+F12` and
`keys=[83886139]`, and two real `Ctrl+F12` presses must fire the Show
Desktop action twice and the applet action zero times - the dashboard
action is a checkable QAction toggling `KWindowSystem::showingDesktop()`,
so pressing twice leaves the desktop as it was for the later
system-shortcuts pass; the single-OK-button "Global Shortcut Shadowing"
error dialog is exercised too: with `activate widget 6=Ctrl+K, Ctrl+L`
active, clicking the button and typing the single chord `Ctrl+K` is shadowed
by the applet's own two-chord registration, so
`KeySequenceValidator::validateGlobalShortcut()` finds the action under
`KGlobalAccel::Shadows` and emits `error("Global Shortcut Shadowing", ...)`;
`KeySequenceHelper::showErrorDialog()` opens a frameless `KMessageDialog(Error)`
with caption `Global Shortcut Shadowing` that is only 407x74 (shorter than
the 90 px two-button prompts, so `wait_new_window` takes an optional minimum
height, 40 px for error dialogs), and one Return press on its focused OK
button closes it. The reverse direction is produced when `show dashboard`
owns `Ctrl+F12` and the recorder gets the two-chord sequence `Ctrl+F12,
Ctrl+K`: `KGlobalAccel::Shadowed` matches the dashboard action, the error
dialog is 487x74, and dismissing it must leave `activate widget 6=none`,
`show dashboard=Ctrl+F12` (`keys=[83886139]`) and `_NET_SHOWING_DESKTOP`
unchanged (`showing_desktop_state()` normalises the absent root property to
0). Rejecting any prompt used to be destructive: the validator emits
`finished()` with the *old* sequence and
`KeySequenceHelper::updateKeySequence()` unconditionally called
`KGlobalAccel::stealShortcutSystemwide(old)`, which looks actions up by key
and therefore stripped the edited action's own registration (kglobalaccel
`keys=[0]`, `kglobalshortcutsrc ...=none`) even though Cancel had just been
clicked; `patches/kdeclarative-keysequence-reject-keep-shortcut.patch` makes
`KeySequenceHelper` remember the last sequence that was current outside of
recording (the recorder itself replaces `currentKeySequence()` with the
rejected candidate before validation) and only steal a sequence being
assigned, never the previous one (rebuild with `ninja -C
build-persist/kdeclarative bin/libkquickcontrolsprivateplugin.so`, then
install the resulting `libkquickcontrolsprivateplugin.so` over
`host-build/kf6-install/lib/x86_64-linux-gnu/qml/org/kde/private/kquickcontrols/`).
The script now checks that after recording `Ctrl+Alt+K`, clicking the button
again, recording `Ctrl+C` and clicking Cancel in the standard "Copy" conflict
prompt, `activate widget 6=Ctrl+Alt+K` stays in `kglobalshortcutsrc`,
kglobalaccel still reports `keys=[201326667]` and a real `Ctrl+Alt+K` press
emits `globalShortcutPressed` for the applet once while `Ctrl+C` stays
silent; the same holds after the Shadowing error (config `Ctrl+K, Ctrl+L`,
`keys=[67108939]`, a real `Ctrl+K` then `Ctrl+L` sequence still triggers the
applet); Clear + Apply after each case returns the action to `none`/`keys=[0]`
and the presses then stay silent; the multi-key boundary cases are covered
too: recording `Ctrl+K, Ctrl+C` (whose second chord is the standard Copy
shortcut) raises no "Conflict with Standard Application Shortcut" prompt
because `KeySequenceValidator::validateStandardShortcut()` calls
`KStandardShortcut::find()` on the whole sequence and the standard shortcut
table only stores single chords, Apply stores `Ctrl+K\, Ctrl+C` and
kglobalaccel fires only when `Ctrl+K` is followed by `Ctrl+C` (`Ctrl+C`
alone and `Ctrl+K` alone stay silent); recording the three-chord sequence
`Ctrl+K, Ctrl+L, Ctrl+J` within `KKeySequenceRecorder`'s 600 ms idle window
(and `MaxKeyCount=4`) also succeeds silently, is written as three escaped
KConfig chords and only triggers after the third chord; both are cleared +
Applied back to `none` and pressed again to prove the grab is gone. The
four-chord maximum `Ctrl+K, Ctrl+L, Ctrl+J, Ctrl+H` is covered too: reaching
`MaxKeyCount=4` finishes recording immediately (no 600 ms idle wait), the
button shows all four chords, a following `Ctrl+M` is ignored (the shortcut
row stays pixel-identical and it does not trigger the action a second time),
Apply writes four escaped KConfig chords, kglobalaccel stays silent for the
first three chords and fires on the fourth, and clear + Apply restores
`none`/`keys=[0]` with the complete four-chord press silent. The
"Global Shortcut Shadowing" (shadowed) error dialog is dismissed with
Escape in this pass (`Return` only as fallback, `shadowed_dismiss_via=escape`)
so both the default-button and `QDialog::rejected` paths are exercised.
The Entries page's shortcut column is exercised end to end through the
Clipboard row (`org.kde.plasma.clipboard`, runtime applet id read from
`plasma-org.kde.plasma.desktop-appletsrc`, 8 or 9 depending on applet creation
order): capturing
`Ctrl+Alt+K` lights the row and the Apply button (`1078` / `744` / `334`
changed pixels) while `[Containments][6][Applets][8][Shortcuts] global=`
stays `none` and kglobalaccel has `activate widget 8` only with `keys=[0]`
(no `ctrl_alt_k=yes`) until Apply is clicked; Apply then writes
`global=Ctrl+Alt+K` (polled into `kglobalshortcutsrc`), registers
`activate widget 8`, and a real press fires that action once while the tray's
own `activate widget 6` stays at 0. The test first checks that the Clipboard
applet's Klipper backend owns `org.kde.klipper` and seeds the X11 clipboard
with `XinM Clipboard r23 marker` through `xclip`, polling
`org.kde.klipper.klipper.getClipboardHistoryMenu` until the marker is
captured (`getClipboardContents` also returns it); an empty Klipper history
is Passive and would not open a popup. Triggering the shortcut then opens the
real 444x444 Clipboard popup (no load-error page: the script greps
`error when loading applet "org.kde.plasma.clipboard"` in `plasmashell.log`
and requires zero, `entries_shortcut_clipboard_load_errors=0`), takes input
focus, is captured to `xinm-plasma-tray-clipboard-applet{,-crop}.png`
(showing the `Clipboard` title, search field, tool icons and the marker row),
and is closed with Escape, leaving the dialog pixel-unchanged
(`entries_shortcut_popup_dismissed_pixels=0`). After closing, the script
kills `xclip`, calls `clearClipboardHistory` and `clearClipboardContents`
and waits for an empty history so the applet returns to Passive hidden and
does not add a Clipboard icon that would shift the later OK2 panel baseline.
The row's clear button (1216,670; located with a 550..705 scan so the new
78 px configure button at x=1252 is filtered out) plus Apply returns
`global=none` / `keys=[0]`, a re-press is silent and the page is
pixel-identical to its pre-capture state. Because Klipper registers its
actions in the same `plasmashell` component, `Component.allShortcutInfos`
prints empty default key arrays as `@ai []`; the three Python parsers accept
that optional `@ai ` type prefix. With two seeded Clipboard entries the popup
search filter is checked visually and by row-band scans (`2` rows / top width
`178` unfiltered, `1` row / `139` filtered by `r23`, `0` rows / `0` for
"No matches"), Escape clears the filter without closing the popup
(`entries_shortcut_clipboard_filter_escape_popup_visible=yes`, restored rows
`2`, restored pixel diff `16`), and Clear History Cancel/Delete are both
confirmed against the Klipper D-Bus history. The r25 pass additionally checks
the row's four hover tools (`entries_shortcut_clipboard_tools_pixels`), opens
the Barcode page and asserts a real QR bitmap, switches its type menu to Data
Matrix (pixel diff `qr_to_datamatrix_pixels`, `config_data_matrix=yes`),
persists it across reopen, returns to the list via Escape both directly and
after closing the type menu with Escape (focus fix), switches back to QR with
the `barcodeType` config removed, then exercises the Edit page: append a draft
and Escape (discard), append ` edited` and click Save (history/current
clipboard updated, list restored), append ` nope` and click Cancel (discarded),
click the second row to copy and move it to the top (popup auto-closes; the
test reopens it with `Ctrl+Alt+K`), and hover + click the trash button to leave
one row with the popup still open. The pending
path is also checked against Cancel: recording `Ctrl+Alt+K` again lights the
row and Apply, clicking Cancel opens the centered "Apply Settings" prompt
whose three buttons sit in the middle band of the dialog (1016,562 Apply /
1102,562 Discard / 1188,562 Cancel; distinct from the dimmed OK/Apply/Cancel
footer at y=789), and clicking Discard closes both dialogs without touching
the config (`none`), kglobalaccel (`keys=[0]`, no `ctrl_alt_k=yes`) or the
shortcut press (0 triggers);
`scripts/notifications-test.sh` checks that `org.freedesktop.Notifications` is
answered by Plasma, then sends a toast with `notify-send` and verifies it by
pixel bounding box, because the applet can be present yet fail to host the
server;
`scripts/check-session-deps.sh` reports missing host tools (`xclip` included),
PySide6 plus `scripts/clipboard-seed-url.py` for the URL-delegate owner, and
XCB/QR/Prison runtime libraries before a session starts (this host resets
`/usr` between rounds; a missing `libxcb-damage.so.0` otherwise removes the
legacy tray silently, `libqrencode.so.4` breaks loading the Clipboard plug-in,
`libdmtx.so.0` is needed by the rebuilt Prison library for Data Matrix,
and `libZXing.so.1` is needed for PDF417/EAN-13;
the script also scans `libKF6Prison.so.6` and `libprisonquickplugin.so` with
`ldd` plus every installed runtime file using `-e` so dangling symlinks are
caught); the same `ldd` scan covers the
`org.kde.kglobalacceld.platforms/KGlobalAccelDXcb.so` plug-in and maps
`libxcb-record.so.0` to `libxcb-record0`: without `libxcb-record0` /
`libxcb-res0` kglobalacceld logs `Could not find any platform plugin` and
every global shortcut trigger stays at 0 even though config writes and
kglobalaccel registration succeed, so a preflight that only checks session
libraries would report `session-deps=ok` on a run where all shortcut tests
silently fail;
`scripts/xinm-root-message-watch.py` selects `SubstructureNotifyMask` on the
X root window and prints every matching ClientMessage (`watch-ready` /
`watch-match` / `watch-summary`) - used to observe window-manager requests
such as `_NET_SHOWING_DESKTOP` in a session that has no window manager;
`scripts/run-qpa-app.sh` renders an application frame to PNG through the QPA;
`scripts/package-kde-stage.sh` assembles a release ZIP.

## Pins

See `manifest.yaml`. `scripts/fetch.sh` performs shallow source checkout into
`third_party/` (ignored by git). Nothing is committed from upstream.

## Build order

1. Qt 6 (Core/Gui/Widgets/Qml) plus the XinM QPA plugin.
2. KF6 tier 1/2/3 frameworks.
3. KDE applications (Dolphin/Kate/Konsole).
4. KWin compositor backend (`platform/xinm/kwin`).
5. Plasma Workspace shell.

Each step has a hard acceptance test in `docs/KDE_PORT.md`.
