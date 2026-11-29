#pragma once
#include <qpa/qplatformintegrationplugin.h>
class QXinMIntegrationPlugin : public QPlatformIntegrationPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QPlatformIntegrationFactoryInterface_iid FILE "xinm.json")
public:
    QPlatformIntegration *create(const QString &key, const QStringList &paramList) override;
};
