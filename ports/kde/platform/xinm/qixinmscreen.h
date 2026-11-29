#pragma once
#include <qpa/qplatformscreen.h>
#include "xinm_surface.h"

class QXinMScreen : public QPlatformScreen
{
public:
    explicit QXinMScreen(const XinM::Surface &surface);
    QRect geometry() const override;
    int depth() const override;
    QImage::Format format() const override;
    qreal refreshRate() const override;
    QString name() const override;

private:
    QRect m_geometry;
};
