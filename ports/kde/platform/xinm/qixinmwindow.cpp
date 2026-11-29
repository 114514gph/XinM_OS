#include "qixinmwindow.h"
#include <QWindow>
#include <qpa/qwindowsysteminterface.h>
#include <QDebug>

QXinMWindow::QXinMWindow(QWindow *window)
    : QPlatformWindow(window)
    , m_geometry(window->geometry())
{
}

void QXinMWindow::setGeometry(const QRect &rect)
{
    m_geometry = rect;
    if (qEnvironmentVariableIsSet("XINM_QPA_DEBUG"))
        qDebug() << "xinm-qpa: setGeometry" << rect;
}
QRect QXinMWindow::geometry() const { return m_geometry; }
void QXinMWindow::setVisible(bool visible)
{
    m_visible = visible;
    if (qEnvironmentVariableIsSet("XINM_QPA_DEBUG"))
        qDebug() << "xinm-qpa: setVisible" << visible << (window() ? window()->size() : QSize());
    if (visible && window() && window()->size().isValid())
        QWindowSystemInterface::handleExposeEvent(window(), QRegion(QRect(QPoint(0, 0), window()->size())));
}
bool QXinMWindow::isExposed() const { return m_visible; }
void QXinMWindow::requestActivateWindow() { QWindow *w = window(); if (w) w->requestActivate(); }
void QXinMWindow::propagateSizeHints() {}
