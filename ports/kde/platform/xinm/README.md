# XinM QPA platform plugin (P0)

The QPA plugin is the boundary between Qt 6 and XinM. It must provide:

- screen(s): geometry, DPI, refresh, format
- window surface: create/destroy, resize, present (software first, EGL later)
- input: keyboard, pointer, wheel, focus, modifiers
- event dispatcher: timerfd/eventfd equivalents mapped to XinM wait queues
- clipboard and drag/drop (P1)
- font database: TTF via XinM font service (P1)
- shared memory buffers for QtGui (P1)

No KDE/Qt code lives here; this is the adapter layer that lets upstream Qt run.
