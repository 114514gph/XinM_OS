/*
    SPDX-License-Identifier: GPL-2.0-or-later

    XinM verification probe: embeds the Konsole KPart (`konsolepart`) in a
    plain QMainWindow, drives the embedded terminal through TerminalInterface
    and prints machine-readable lines for the Xvfb session test.

    It also enumerates the installed `konsoleplugins` (Quick Commands, SSH
    Manager) and checks that each plugin factory can be loaded.

    Exit code 0 means the part loaded and a terminal widget is on screen; the
    session test greps the stdout lines for the details.
*/

#include <QApplication>
#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QMainWindow>
#include <QTextStream>
#include <QTimer>

#include <KParts/PartLoader>
#include <KParts/ReadOnlyPart>
#include <KPluginFactory>
#include <KPluginMetaData>
#include <kde_terminal_interface.h>

namespace
{
void report(const QString &line)
{
    QTextStream out(stdout);
    out << line << Qt::endl;
}
}

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("xinm-konsolepart-probe"));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("XinM KonsolePart probe"));
    parser.addHelpOption();
    parser.addOption(QCommandLineOption(QStringList() << QStringLiteral("hold-ms"),
                                        QStringLiteral("How long to keep the window open (ms)"),
                                        QStringLiteral("ms"), QStringLiteral("20000")));
    parser.addOption(QCommandLineOption(QStringList() << QStringLiteral("input"),
                                        QStringLiteral("Text sent through TerminalInterface::sendInput"),
                                        QStringLiteral("text"), QStringLiteral("printf 'XINM-KPARTS-OK\\n'\n")));
    parser.process(app);

    bool ok = false;
    int holdMs = parser.value(QStringLiteral("hold-ms")).toInt(&ok);
    if (!ok || holdMs < 1000) {
        holdMs = 20000;
    }

    // 1. Konsole plugins (Quick Commands, SSH Manager): metadata + factory load.
    const QList<KPluginMetaData> plugins = KPluginMetaData::findPlugins(QStringLiteral("konsoleplugins"));
    report(QStringLiteral("konsoleplugins-count=%1").arg(plugins.size()));
    for (const KPluginMetaData &meta : plugins) {
        const KPluginFactory::Result<KPluginFactory> factory = KPluginFactory::loadFactory(meta);
        report(QStringLiteral("konsoleplugin id=%1 name=%2 version=%3 factory=%4")
                 .arg(meta.pluginId(), meta.name(), meta.version(), factory ? QStringLiteral("yes") : QStringLiteral("no")));
        if (!factory) {
            report(QStringLiteral("konsoleplugin-error id=%1 error=%2").arg(meta.pluginId(), factory.errorText));
        }
    }

    // 2. konsolepart: the KParts terminal component.
    const KPluginMetaData partMeta = KPluginMetaData::findPluginById(QStringLiteral("kf6/parts"), QStringLiteral("konsolepart"));
    if (!partMeta.isValid()) {
        report(QStringLiteral("konsolepart-meta=no"));
        return 3;
    }
    report(QStringLiteral("konsolepart-meta=yes file=%1").arg(partMeta.fileName()));

    QMainWindow window;
    window.setWindowTitle(QStringLiteral("XinM KonsolePart Probe"));
    window.resize(900, 560);
    window.move(120, 120);

    const KPluginFactory::Result<KParts::ReadOnlyPart> result = KParts::PartLoader::instantiatePart<KParts::ReadOnlyPart>(partMeta, nullptr, &window);
    if (!result) {
        report(QStringLiteral("konsolepart-loaded=no error=%1").arg(result.errorText));
        return 4;
    }
    KParts::ReadOnlyPart *part = result.plugin;
    report(QStringLiteral("konsolepart-loaded=yes class=%1").arg(QString::fromLatin1(part->metaObject()->className())));

    QWidget *widget = part->widget();
    if (!widget) {
        report(QStringLiteral("konsolepart-widget=no"));
        return 5;
    }
    report(QStringLiteral("konsolepart-widget=yes"));
    window.setCentralWidget(widget);
    window.show();

    TerminalInterface *terminal = qobject_cast<TerminalInterface *>(part);
    report(terminal ? QStringLiteral("terminal-interface=yes") : QStringLiteral("terminal-interface=no"));
    if (terminal) {
        const QString input = parser.value(QStringLiteral("input"));
        QTimer::singleShot(3000, &window, [terminal, input]() {
            terminal->sendInput(input);
            report(QStringLiteral("terminal-input-sent=yes"));
        });
        QTimer::singleShot(7000, &window, [terminal]() {
            report(QStringLiteral("terminal-process-id=%1").arg(terminal->terminalProcessId()));
            report(QStringLiteral("terminal-profile=%1").arg(terminal->currentProfileName()));
        });
    }

    QTimer::singleShot(holdMs, &app, &QCoreApplication::quit);
    return app.exec();
}