#pragma once
#include <qpa/qplatformwindow.h>

class QXinMWindow : public QPlatformWindow
{
public:
    explicit QXinMWindow(QWindow *window);
    void setGeometry(const QRect &rect) override;
    QRect geometry() const override;
    void setVisible(bool visible) override;
    bool isExposed() const override;
    void requestActivateWindow() override;
    void propagateSizeHints() override;

private:
    QRect m_geometry;
    bool m_visible = false;
};
