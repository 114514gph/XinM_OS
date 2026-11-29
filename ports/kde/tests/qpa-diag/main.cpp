// Diagnostic for the XinM QPA plug-in: prints the palette/font state that real
// KDE Widgets code sees and paints a QFrame the same way KCalcDisplay does, so a
// blank display area can be attributed to palette, font metrics or the QPA
// backing store instead of guesswork.

#include <QApplication>
#include <QFontDatabase>
#include <QFontMetrics>
#include <QFrame>
#include <QPainter>
#include <QStyle>
#include <QStyleOption>
#include <QTimer>
#include <QDebug>

#include <KColorScheme>

int main(int argc, char **argv)
{
    QApplication app(argc, argv);

    const QPalette pal = app.palette();
    qInfo() << "app palette Window" << pal.color(QPalette::Window).name()
            << "WindowText" << pal.color(QPalette::WindowText).name()
            << "Base" << pal.color(QPalette::Base).name()
            << "Text" << pal.color(QPalette::Text).name();

    KColorScheme scheme(QPalette::Active, KColorScheme::Window);
    qInfo() << "KColorScheme Window foreground" << scheme.foreground().color().name()
            << "background" << scheme.background().color().name();
    KColorScheme schemeView(QPalette::Active, KColorScheme::View);
    qInfo() << "KColorScheme View foreground" << schemeView.foreground().color().name()
            << "background" << schemeView.background().color().name();

    const QFont sys = QFontDatabase::systemFont(QFontDatabase::GeneralFont);
    qInfo() << "systemFont GeneralFont" << sys.toString()
            << "pointSize" << sys.pointSize() << "pointSizeF" << sys.pointSizeF()
            << "pixelSize" << sys.pixelSize();

    QFont bold = sys;
    bold.setWeight(QFont::Bold);
    bold.setPointSizeF(bold.pointSizeF() * 1.4);
    qInfo() << "kcalc default DisplayFont ->" << bold.toString()
            << "pointSize" << bold.pointSize() << "pointSizeF" << bold.pointSizeF();
    qInfo() << "metrics height of that font" << QFontMetrics(bold).height();

    QFrame frame;
    frame.resize(560, 90);
    frame.setBackgroundRole(QPalette::Base);
    frame.setForegroundRole(QPalette::Text);
    frame.setContentsMargins(6, 0, 6, 6);

    // Same computation as KCalcDisplay::updateFont().
    QFont newFont(bold);
    newFont.setPointSizeF(qMax(double(bold.pointSize()),
                               qMin(frame.contentsRect().height() / 4.5,
                                    frame.contentsRect().width() / 24.6)));
    frame.setFont(newFont);
    qInfo() << "fitted font pointSizeF" << newFont.pointSizeF()
            << "pixelSize" << newFont.pixelSize()
            << "metrics" << QFontMetrics(frame.font()).height();

    frame.show();
    QTimer::singleShot(300, [&frame]() {
        frame.grab().save(QStringLiteral("/tmp/qpa-diag-frame.png"));
        qApp->quit();
    });
    return app.exec();
}
