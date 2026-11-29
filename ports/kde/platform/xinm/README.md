# XinM QPA plugin (P0)

Status: host smoke test passes; target XinM backend is not wired yet.

This plugin is the boundary that lets upstream Qt 6 create windows on XinM.
The current P0 backend uses a software surface and dumps the composed frame to
`/tmp/xinm-qpa-last.ppm`, so the Qt render path can be checked without a physical
display. The target backend replaces `xinm_surface.cpp` with the XinM
framebuffer/DRM adapter; the QPA classes above do not change.

Verified on the host:

```sh
# Qt 6.8.3 official prefix; KF6 prefix only needed by KF6 test apps.
QT_QPA_PLATFORM=xinm \
QT_QPA_PLATFORM_PLUGIN_PATH=$PWD/host-build/qpa \
LD_LIBRARY_PATH=$PWD/host-build/qt-official/lib:$PWD/host-build/kf6-install/lib/x86_64-linux-gnu \
XINM_QPA_DEBUG=1 \
./kxmlgui_smoke
```

Result: plugin loads, a real `KXmlGuiWindow` opens at 900x520, the menu bar and
central label are rendered into the 1920x1080 surface, and the last frame is
written to `/tmp/xinm-qpa-last.ppm`. On Unix the host build uses
`QFreeTypeFontDatabase`; put a TTF into `QLibraryInfo::path(FontsPath)` (for
example `host-build/qt-official/lib/fonts/DejaVuSans.ttf`). The target XinM
build must supply its own font database instead. This is Qt/KF6-on-host, not
on XinM.

`propagateSizeHints()` is implemented as a no-op. The platform window also
seeds `m_geometry` from `QWindow::geometry()` in its constructor; without that
seed, non-`KXmlGuiWindow` applications report 0x0 and never map. `KCharSelect`
exercised both fixes.

Target checklist:
- `QT_QPA_PLATFORM=xinm` selects this plugin on XinM
- one `QWindow` opens at 800x600
- keyboard and pointer events reach Qt
- last frame dump is non-blank

Build (with Qt 6.8):

```sh
cmake -S . -B build -G Ninja -DCMAKE_PREFIX_PATH=/path/to/Qt/6.8
cmake --build build
```
