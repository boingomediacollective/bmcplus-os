#pragma once
#include "qwayland-zkde-screencast-unstable-v1.h"
#include <QtWaylandClient/QWaylandClientExtension>

// The window manager's moving picture of a screen or a window: for recording and for sharing in a call.
class CastStream : public QObject, public QtWayland::zkde_screencast_stream_unstable_v1 {
    Q_OBJECT
public:
    explicit CastStream(::zkde_screencast_stream_unstable_v1 *s) : QtWayland::zkde_screencast_stream_unstable_v1(s) {}
    ~CastStream() override { close(); }
Q_SIGNALS:
    void ready(uint node);
    void broke();
protected:
    void zkde_screencast_stream_unstable_v1_created(uint32_t node) override { Q_EMIT ready(node); }
    void zkde_screencast_stream_unstable_v1_failed(const QString &why) override { qWarning("moving picture: %s", qPrintable(why)); Q_EMIT broke(); }
    void zkde_screencast_stream_unstable_v1_closed() override { Q_EMIT broke(); }
};

class CastManager : public QWaylandClientExtensionTemplate<CastManager>, public QtWayland::zkde_screencast_unstable_v1 {
    Q_OBJECT
public:
    CastManager() : QWaylandClientExtensionTemplate(1) { initialize(); }
};
