#pragma once
#include <QQuickImageProvider>

// Line icons drawn sharp at any size: image://glyph/<name>/<rrggbb>
class Glyphs : public QQuickImageProvider {
public:
    Glyphs() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override;
    static bool has(const QString &name);
};
