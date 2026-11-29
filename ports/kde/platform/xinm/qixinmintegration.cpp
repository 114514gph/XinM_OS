#include "qixinmintegration.h"
#include <QDebug>
#include "qixinmscreen.h"
#include "qixinmwindow.h"
#include "qixinmbackingstore.h"
#include <qpa/qplatformwindow.h>
#include <qpa/qwindowsysteminterface.h>
#include <QAbstractEventDispatcher>
#include <QFile>
#include <QGuiApplication>
#include <QTimer>
#include <QWindow>
#if defined(Q_OS_UNIX)
#include <private/qunixeventdispatcher_qpa_p.h>
#include <private/qfreetypefontdatabase_p.h>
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
    if (qEnvironmentVariableIsSet("XINM_QPA_DEBUG"))
        qDebug() << "xinm-qpa: createPlatformWindow" << window->size();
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

QPlatformFontDatabase *QXinMIntegration::fontDatabase() const
{
#if defined(Q_OS_UNIX)
    return new QFreeTypeFontDatabase;
#else
    return QPlatformIntegration::fontDatabase();
#endif
}

void QXinMIntegration::initialize()
{
    QWindowSystemInterface::handleScreenAdded(m_screen, true);
    startScriptedInput();
}

// Headless verification aid. When XINM_QPA_SCRIPT points at a text file the
// plug-in replays keyboard input into the focused window, one line at a time:
//
//   sleep:500          wait 500 ms
//   type:ls -l         synthesize KeyPress/KeyRelease for every character
//   key:Return         named keys: Return Tab Escape Backspace Space Up Down
//                      Left Right Home End Delete
//
// This exists so QEMU/photobooth runs of real KDE applications can show a
// prompt, a menu or a computation instead of an untouched first frame.
namespace {
struct ScriptedInput {
    QStringList lines;
    int index = 0;
};

QWindow *scriptTarget()
{
    if (QWindow *fw = QGuiApplication::focusWindow())
        return fw;
    const QWindowList windows = QGuiApplication::topLevelWindows();
    for (QWindow *w : windows) {
        if (w->isVisible())
            return w;
    }
    return nullptr;
}

Qt::Key namedKey(const QString &name)
{
    if (name == QLatin1String("Return") || name == QLatin1String("Enter"))
        return Qt::Key_Return;
    if (name == QLatin1String("Tab"))
        return Qt::Key_Tab;
    if (name == QLatin1String("Escape"))
        return Qt::Key_Escape;
    if (name == QLatin1String("Backspace"))
        return Qt::Key_Backspace;
    if (name == QLatin1String("Delete"))
        return Qt::Key_Delete;
    if (name == QLatin1String("Space"))
        return Qt::Key_Space;
    if (name == QLatin1String("Up"))
        return Qt::Key_Up;
    if (name == QLatin1String("Down"))
        return Qt::Key_Down;
    if (name == QLatin1String("Left"))
        return Qt::Key_Left;
    if (name == QLatin1String("Right"))
        return Qt::Key_Right;
    if (name == QLatin1String("Home"))
        return Qt::Key_Home;
    if (name == QLatin1String("End"))
        return Qt::Key_End;
    if (name == QLatin1String("PageUp"))
        return Qt::Key_PageUp;
    if (name == QLatin1String("PageDown"))
        return Qt::Key_PageDown;
    if (name == QLatin1String("F1"))
        return Qt::Key_F1;
    return Qt::Key_unknown;
}

Qt::Key keyForText(const QChar &c)
{
    if (c.isLetter())
        return Qt::Key(c.toUpper().unicode());
    if (c.isDigit())
        return Qt::Key(c.unicode());
    if (c == QLatin1Char(' '))
        return Qt::Key_Space;
    return Qt::Key_unknown;
}
}

void QXinMIntegration::startScriptedInput()
{
    const QString path = qEnvironmentVariable("XINM_QPA_SCRIPT");
    if (path.isEmpty())
        return;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        qWarning() << "xinm-qpa: cannot open script" << path;
        return;
    }
    auto *state = new ScriptedInput;
    state->lines = QString::fromUtf8(file.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);

    m_scriptTimer = new QTimer();
    m_scriptTimer->setInterval(15);
    QObject::connect(m_scriptTimer, &QTimer::timeout, m_scriptTimer, [this, state]() {
        if (state->index >= state->lines.size()) {
            m_scriptTimer->stop();
            return;
        }
        const QString line = state->lines.at(state->index).trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) {
            ++state->index;
            return;
        }
        QWindow *target = scriptTarget();
        if (!target)
            return; // wait for the first mapped window
        if (line.startsWith(QLatin1String("sleep:"))) {
            // handled synchronously by stretching the next tick through a busy
            // wait-free counter: simply delay by stopping the timer once.
            ++state->index;
            const int ms = line.mid(6).toInt();
            m_scriptTimer->setInterval(qMax(15, ms));
            return;
        }
        m_scriptTimer->setInterval(15);
        if (line.startsWith(QLatin1String("type:"))) {
            const QString text = line.mid(5);
            for (const QChar &c : text) {
                QWindowSystemInterface::handleKeyEvent(target, QEvent::KeyPress, keyForText(c), Qt::NoModifier, QString(c));
                QWindowSystemInterface::handleKeyEvent(target, QEvent::KeyRelease, keyForText(c), Qt::NoModifier, QString(c));
            }
        } else if (line.startsWith(QLatin1String("key:"))) {
            const QString name = line.mid(4);
            const Qt::Key key = namedKey(name);
            if (key != Qt::Key_unknown) {
                QWindowSystemInterface::handleKeyEvent(target, QEvent::KeyPress, key, Qt::NoModifier, QString());
                QWindowSystemInterface::handleKeyEvent(target, QEvent::KeyRelease, key, Qt::NoModifier, QString());
            } else if (name.size() == 1) {
                const QChar c = name.at(0);
                QWindowSystemInterface::handleKeyEvent(target, QEvent::KeyPress, keyForText(c), Qt::NoModifier, name);
                QWindowSystemInterface::handleKeyEvent(target, QEvent::KeyRelease, keyForText(c), Qt::NoModifier, name);
            }
        } else if (line == QLatin1String("dump")) {
            qInfo() << "xinm-qpa: script dump of focus window" << target;
        }
        ++state->index;
    });
    m_scriptTimer->start();
}
