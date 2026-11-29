#include "qixinmplugin.h"
#include "qixinmintegration.h"

QPlatformIntegration *QXinMIntegrationPlugin::create(const QString &key, const QStringList &paramList)
{
    Q_UNUSED(paramList);
    if (key.compare(QLatin1String("xinm"), Qt::CaseInsensitive) == 0)
        return new QXinMIntegration;
    return nullptr;
}
