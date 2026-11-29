# XinM QPA plugin (P0)

Status: host smoke test passes; target XinM backend is not wired yet.

This plugin is the boundary that lets upstream Qt 6 create windows on XinM.
The current P0 backend uses a software surface and dumps the composed frame to
`/tmp/xinm-qpa-last.ppm`, so the Qt render path can be checked without a physical
display. The target backend replaces `xinm_surface.cpp` with the XinM
framebuffer/DRM adapter; the QPA classes above do not change.

Verified on the host:

```sh
# Qt 6.8 build tree at /tmp/qtbuild
QT_QPA_PLATFORM=xinm \
QT_QPA_PLATFORM_PLUGIN_PATH=$PWD/build \
LD_LIBRARY_PATH=/tmp/qtbuild/lib \
./smoke
```

Result: plugin loads, `QWidget` opens, 1920x1080 surface is non-black and
contains the test frame. This is Qt-on-host, not Qt-on-XinM.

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
