/*
    SPDX-License-Identifier: LGPL-2.0-or-later

    XinM verification probe: registers one or more real StatusNotifierItems in
    the requested state. `Passive` items are what the system tray's expander
    ("Show hidden icons") lists, so this is the fixture for exercising the
    hidden-items grid with more than the single Notifications plasmoid entry.
    No window is created on purpose: only the tray entries should be visible.
*/

#include <KStatusNotifierItem>
#include <QApplication>
#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QDebug>
#include <QList>

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("xinm-sni-probe"));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("XinM StatusNotifierItem state probe"));
    parser.addHelpOption();
    parser.addOption(QCommandLineOption(QStringList() << QStringLiteral("count"),
                                        QStringLiteral("Number of items to register"),
                                        QStringLiteral("count"), QStringLiteral("1")));
    parser.addOption(QCommandLineOption(QStringList() << QStringLiteral("id-prefix"),
                                        QStringLiteral("StatusNotifier id prefix (item i gets <prefix>-i)"),
                                        QStringLiteral("prefix"), QStringLiteral("xinm-sni")));
    parser.addOption(QCommandLineOption(QStringList() << QStringLiteral("title-prefix"),
                                        QStringLiteral("Title prefix (item i gets \"<prefix> <i>\")"),
                                        QStringLiteral("title"), QStringLiteral("XinM")));
    parser.addOption(QCommandLineOption(QStringList() << QStringLiteral("icon"),
                                        QStringLiteral("Theme icon name"),
                                        QStringLiteral("name"), QStringLiteral("xinm-sni-probe")));
    parser.addOption(QCommandLineOption(QStringList() << QStringLiteral("status"),
                                        QStringLiteral("Passive, Active or NeedsAttention"),
                                        QStringLiteral("state"), QStringLiteral("passive")));
    parser.process(app);

    bool ok = false;
    int count = parser.value(QStringLiteral("count")).toInt(&ok);
    if (!ok || count < 1) {
        qCritical() << "invalid --count";
        return 2;
    }
    count = qMin(count, 32);

    const QString state = parser.value(QStringLiteral("status")).toLower();
    KStatusNotifierItem::ItemStatus status = KStatusNotifierItem::Passive;
    if (state == QLatin1String("active")) {
        status = KStatusNotifierItem::Active;
    } else if (state == QLatin1String("needsattention") || state == QLatin1String("attention")) {
        status = KStatusNotifierItem::NeedsAttention;
    } else if (state != QLatin1String("passive")) {
        qCritical() << "invalid --status" << state;
        return 2;
    }

    const QString idPrefix = parser.value(QStringLiteral("id-prefix"));
    const QString titlePrefix = parser.value(QStringLiteral("title-prefix"));
    const QString icon = parser.value(QStringLiteral("icon"));

    QList<KStatusNotifierItem *> items;
    items.reserve(count);
    for (int i = 1; i <= count; ++i) {
        auto *item = new KStatusNotifierItem(QStringLiteral("%1-%2").arg(idPrefix).arg(i), &app);
        const QString title = QStringLiteral("%1 %2").arg(titlePrefix).arg(i);
        item->setTitle(title);
        item->setIconByName(icon);
        item->setToolTip(icon, title, QStringLiteral("XinM StatusNotifierItem probe"));
        item->setCategory(KStatusNotifierItem::ApplicationStatus);
        item->setStatus(status);
        items.append(item);
    }

    qInfo().noquote() << QStringLiteral("xinm-sni-passive-probe: registered %1 item(s) idPrefix=%2 status=%3")
                             .arg(items.count())
                             .arg(idPrefix, state);
    return app.exec();
}