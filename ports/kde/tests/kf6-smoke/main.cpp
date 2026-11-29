#include <QApplication>
#include <QWidget>
#include <QTimer>
#include <KTitleWidget>
int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    QWidget w;
    w.resize(840, 180);
    w.setStyleSheet("background:#1b2230;");
    KTitleWidget title(&w);
    title.setText("KF6 CoreAddons + KConfig + KWidgetsAddons");
    title.setGeometry(20, 20, 800, 120);
    w.show();
    QTimer::singleShot(1200, &app, &QCoreApplication::quit);
    return app.exec();
}
