#include "qixinmscreen.h"

QXinMScreen::QXinMScreen(const XinM::Surface &surface)
    : m_geometry(0, 0, surface.width, surface.height)
{
}

QRect QXinMScreen::geometry() const { return m_geometry; }
int QXinMScreen::depth() const { return 32; }
QImage::Format QXinMScreen::format() const { return QImage::Format_RGB32; }
qreal QXinMScreen::refreshRate() const { return 60.0; }
QString QXinMScreen::name() const { return QStringLiteral("XinM Framebuffer"); }
