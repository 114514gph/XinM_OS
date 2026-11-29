#include "qixinmwindow.h"
#include <QWindow>
#include <qpa/qwindowsysteminterface.h>

QXinMWindow::QXinMWindow(QWindow *window)
    : QPlatformWindow(window)
{
}

void QXinMWindow::setGeometry(const QRect &rect) { m_geometry = rect; }
QRect QXinMWindow::geometry() const { return m_geometry; }
void QXinMWindow::setVisible(bool visible)
{
    m_visible = visible;
    if (visible && window())
        QWindowSystemInterface::handleExposeEvent(window(), QRegion(QRect(QPoint(0, 0), window()->size())));
}
bool QXinMWindow::isExposed() const { return m_visible; }
void QXinMWindow::requestActivateWindow() { QWindow *w = window(); if (w) w->requestActivate(); }
