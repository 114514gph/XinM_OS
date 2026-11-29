#pragma once
#include <qpa/qplatformintegration.h>
#include "xinm_surface.h"

class QTimer;
class QXinMScreen;
class QXinMIntegration : public QPlatformIntegration
{
public:
    QXinMIntegration();
    ~QXinMIntegration() override;
    bool hasCapability(Capability cap) const override;
    QPlatformWindow *createPlatformWindow(QWindow *window) const override;
    QPlatformBackingStore *createPlatformBackingStore(QWindow *window) const override;
    QAbstractEventDispatcher *createEventDispatcher() const override;
    QPlatformFontDatabase *fontDatabase() const override;
    void initialize() override;

private:
    void startScriptedInput();

    XinM::Surface m_surface;
    QXinMScreen *m_screen = nullptr;
    QTimer *m_scriptTimer = nullptr;
};
