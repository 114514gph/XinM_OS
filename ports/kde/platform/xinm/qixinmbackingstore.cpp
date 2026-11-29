#include "qixinmbackingstore.h"
#include <QWindow>
#include <QPainter>

QXinMBackingStore::QXinMBackingStore(QWindow *window, XinM::Surface *surface)
    : QPlatformBackingStore(window), m_surface(surface)
{
    m_image = QImage(window->size(), QImage::Format_RGB32);
    m_image.fill(Qt::black);
}

QPaintDevice *QXinMBackingStore::paintDevice() { return &m_image; }

void QXinMBackingStore::flush(QWindow *window, const QRegion &region, const QPoint &offset)
{
    Q_UNUSED(region);
    if (m_surface && window)
        XinM::present(m_surface, m_image, window->x() + offset.x(), window->y() + offset.y());
}

void QXinMBackingStore::resize(const QSize &size, const QRegion &staticContents)
{
    Q_UNUSED(staticContents);
    if (m_image.size() != size) {
        m_image = QImage(size, QImage::Format_RGB32);
        m_image.fill(Qt::black);
    }
}
