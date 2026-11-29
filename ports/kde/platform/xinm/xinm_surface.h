#pragma once
#include <QImage>

namespace XinM {

struct Surface {
    int width = 1920;
    int height = 1080;
    QImage image;
};

bool open(Surface *surface, int width, int height);
void present(Surface *surface, const QImage &frame, int x, int y);
void close(Surface *surface);

} // namespace XinM
