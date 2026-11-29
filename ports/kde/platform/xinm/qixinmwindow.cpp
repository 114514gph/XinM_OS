#include "qixinmwindow.h"
#include <QWindow>

QXinMWindow::QXinMWindow(QWindow *window)
    : QPlatformWindow(window)
{
}

void QXinMWindow::setGeometry(const QRect &rect) { m_geometry = rect; }
QRect QXinMWindow::geometry() const { return m_geometry; }
void QXinMWindow::setVisible(bool visible) { m_visible = visible; }
bool QXinMWindow::isExposed() const { return m_visible; }
void QXinMWindow::requestActivateWindow() { QWindow *w = window(); if (w) w->requestActivate(); }
