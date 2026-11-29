#include "xinm_surface.h"
#include <QDebug>
#include <QPainter>

namespace XinM {

// P0 host fallback. The target implementation replaces this file with the
// XinM framebuffer/DRM adapter; the QPA layer above stays unchanged.
bool open(Surface *surface, int width, int height)
{
    surface->width = width;
    surface->height = height;
    surface->image = QImage(width, height, QImage::Format_RGB32);
    surface->image.fill(Qt::black);
    qInfo("xinm-qpa: surface %dx%d", width, height);
    return !surface->image.isNull();
}

void present(Surface *surface, const QImage &frame, int x, int y)
{
    if (surface->image.isNull())
        return;
    // P0 instrumentation: copy the damaged frame into the backing surface and
    // dump the last frame so the adapter can be checked without a display.
    const QRect dst(x, y, frame.width(), frame.height());
    QPainter p(&surface->image);
    p.drawImage(dst.topLeft(), frame);
    p.end();
    surface->image.save("/tmp/xinm-qpa-last.ppm");
}

void close(Surface *surface)
{
    surface->image = QImage();
}

} // namespace XinM
