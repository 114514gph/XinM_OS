#include "qixinmintegration.h"
#include "qixinmscreen.h"
#include "qixinmwindow.h"
#include "qixinmbackingstore.h"
#include <qpa/qplatformwindow.h>
#include <QAbstractEventDispatcher>
#if defined(Q_OS_UNIX)
#include <qunixeventdispatcher_qpa_p.h>
#endif

QXinMIntegration::QXinMIntegration()
{
    XinM::open(&m_surface, 1920, 1080);
    m_screen = new QXinMScreen(m_surface);
}

QXinMIntegration::~QXinMIntegration()
{
    delete m_screen;
    XinM::close(&m_surface);
}

bool QXinMIntegration::hasCapability(Capability cap) const
{
    return cap == MultipleWindows || cap == WindowManagement;
}

QPlatformWindow *QXinMIntegration::createPlatformWindow(QWindow *window) const
{
    return new QXinMWindow(window);
}

QPlatformBackingStore *QXinMIntegration::createPlatformBackingStore(QWindow *window) const
{
    return new QXinMBackingStore(window, const_cast<XinM::Surface *>(&m_surface));
}

QAbstractEventDispatcher *QXinMIntegration::createEventDispatcher() const
{
#if defined(Q_OS_UNIX)
    return new QUnixEventDispatcherQPA;
#else
    return nullptr; // target backend supplies its own dispatcher
#endif
}

QPlatformScreen *QXinMIntegration::primaryScreen() const { return m_screen; }
