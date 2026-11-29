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
    if (visible && window()) {
        propagateSizeHints();
        const QSize size = window()->size().isValid() && !window()->size().isEmpty() ? window()->size() : m_geometry.size();
        if (!size.isEmpty()) {
            QWindowSystemInterface::handleExposeEvent(window(), QRegion(QRect(QPoint(0, 0), size)));
            if (window()->type() == Qt::Window || window()->type() == Qt::Dialog)
                QWindowSystemInterface::handleFocusWindowChanged(window(), Qt::ActiveWindowFocusReason);
        }
    }
}

bool QXinMWindow::isExposed() const { return m_visible; }
void QXinMWindow::requestActivateWindow() { QWindow *w = window(); if (w) w->requestActivate(); }

// A compositor never maps a zero-sized toplevel. KDE applications that call
// KMainWindow::setupGUI() without an explicit default size end up asking for a
// 0x0 window when no platform theme reports a useful size hint, which used to
// leave real frames empty. Clamp to the window's minimum size or a 1024x720
// fallback and report the corrected geometry back to Qt.
void QXinMWindow::propagateSizeHints()
{
    QWindow *w = window();
    if (!w)
        return;
    QSize min = w->minimumSize();
    QSize size = w->size();
    if (size.isEmpty() || !size.isValid())
        size = QSize(1024, 720);
    if (!min.isEmpty() && min.isValid())
        size = size.expandedTo(min);
    if (size != w->size()) {
        m_geometry = QRect(m_geometry.topLeft(), size);
        if (qEnvironmentVariableIsSet("XINM_QPA_DEBUG"))
            qDebug() << "xinm-qpa: propagateSizeHints ->" << size;
        QWindowSystemInterface::handleGeometryChange(w, m_geometry);
    }
}
