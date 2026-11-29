# XinM QPA plugin (P0)

Status: source scaffold only. Not compiled or run on XinM yet.

This plugin is the boundary that lets upstream Qt 6 create windows on XinM.
The P0 backend uses a software surface and writes `/tmp/xinm-qpa-last.ppm` so
the render path can be checked without a physical display. The target backend
will replace `xinm_surface.cpp` with the XinM framebuffer/DRM adapter; the QPA
classes above do not change.

Build (host Qt 6.8, when available):

```sh
cmake -S . -B build -DCMAKE_PREFIX_PATH=/path/to/Qt/6.8/gcc_64
cmake --build build
```

Target checklist:
- `QT_QPA_PLATFORM=xinm` selects this plugin
- one `QWindow` opens at 800x600
- keyboard and pointer events reach Qt
- last frame dump is non-blank
