#pragma once
#include <QPainter>
#include <QQuickImageProvider>
#include <QRadialGradient>

// A soft round light: image://glow/<rrggbb>
class Glow : public QQuickImageProvider {
public:
    Glow() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &) override
    {
        QImage img(300, 240, QImage::Format_ARGB32_Premultiplied);
        img.fill(Qt::transparent);
        QPainter p(&img);
        p.scale(1, .8);
        QColor c(QLatin1Char('#') + id);
        QRadialGradient g(150, 150, 150);
        for (int i = 0; i <= 10; ++i) {
            const qreal t = i / 10.;
            c.setAlphaF(float((1 - t) * (1 - t)));
            g.setColorAt(t, c);
        }
        p.fillRect(QRect(0, 0, 300, 300), g);
        if (size)
            *size = img.size();
        return img;
    }
};
