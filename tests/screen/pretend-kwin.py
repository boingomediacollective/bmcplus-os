#!/usr/bin/env python3
"""The window manager's screenshot service, for sessions that run without it. Gives a plain blue picture."""
import os, sys, threading
import dbus, dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

W, H = int(sys.argv[1]), int(sys.argv[2])


class Shots(dbus.service.Object):
    def shoot(self, w, h, fd):
        fd = fd.take()
        row = bytes([150, 60, 20, 255]) * w
        def send():
            with os.fdopen(fd, "wb") as out:
                for _ in range(h):
                    out.write(row)
        threading.Thread(target=send, daemon=True).start()
        u = dbus.UInt32
        return dbus.Dictionary({"type": "raw", "format": u(4), "width": u(w), "height": u(h), "stride": u(w * 4)}, signature="sv")

    @dbus.service.method("org.kde.KWin.ScreenShot2", in_signature="a{sv}h", out_signature="a{sv}")
    def CaptureActiveScreen(self, options, pipe): return self.shoot(W, H, pipe)

    @dbus.service.method("org.kde.KWin.ScreenShot2", in_signature="sa{sv}h", out_signature="a{sv}")
    def CaptureWindow(self, handle, options, pipe): return self.shoot(640, 400, pipe)


DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
name = dbus.service.BusName("org.kde.KWin", bus)
Shots(bus, "/org/kde/KWin/ScreenShot2")
GLib.MainLoop().run()
