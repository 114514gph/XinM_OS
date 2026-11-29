#include <QApplication>
#include <QLabel>
#include <QTimer>
#include <KAboutData>
#include <KXmlGuiWindow>

int main(int argc, char **argv)
{
    KAboutData about("kxmlgui_smoke", "KXmlGui Smoke", QStringLiteral("0.1"),
                     QStringLiteral("KXmlGui on XinM QPA"), KAboutLicense::GPL,
                     QStringLiteral("XinM"), QStringLiteral("https://github.com/114514gph/XinM_OS"),
                     QStringLiteral("kxmlgui@xinm.invalid"));
    KAboutData::setApplicationData(about);

    QApplication app(argc, argv);
    KXmlGuiWindow *window = new KXmlGuiWindow;
    window->setAttribute(Qt::WA_DeleteOnClose, false);
    window->setupGUI(QSize(900, 520));
    window->setWindowTitle("KF6 KXmlGui on XinM QPA");
    auto *label = new QLabel("KXmlGuiWindow is running through the XinM QPA plugin", window);
    label->setAlignment(Qt::AlignCenter);
    label->setStyleSheet("background:#182030; color:#ffffff; font-size:28px;");
    window->setCentralWidget(label);
    window->setMinimumSize(900, 520);
    window->resize(900, 520);
    window->winId();
    window->show();
    window->resize(900, 520);
    window->update();
    QTimer::singleShot(300, window, [window]() { window->repaint(); });
    QTimer::singleShot(1500, &app, &QCoreApplication::quit);
    int rc = app.exec();
    delete window;
    return rc;
}
