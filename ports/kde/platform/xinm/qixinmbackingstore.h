#pragma once
#include <qpa/qplatformbackingstore.h>
#include <QImage>
#include "xinm_surface.h"

class QXinMBackingStore : public QPlatformBackingStore
{
public:
    QXinMBackingStore(QWindow *window, XinM::Surface *surface);
    QPaintDevice *paintDevice() override;
    void flush(QWindow *window, const QRegion &region, const QPoint &offset) override;
    void resize(const QSize &size, const QRegion &staticContents) override;

private:
    QImage m_image;
    XinM::Surface *m_surface;
};
