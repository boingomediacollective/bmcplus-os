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


class Scripts(dbus.service.Object):
    """Answers the shell's question about open windows with two that are always there."""
    @dbus.service.method("org.kde.kwin.Scripting", in_signature="ss", out_signature="i")
    def loadScript(self, path, name):
        import json, re
        text = open(path).read()
        ticket = re.search(r'"tell", "([0-9a-f-]+)"', text)
        if ticket:
            at = lambda n, app, space, x, y, w, h: dict(id="{00000000-0000-0000-0000-00000000000%d}" % n, pid=1, app=app, title=app, space=space, x=x, y=y, w=w, h=h, aw=1536, ah=818, full=False, small=False, screen="A")
            told = json.dumps(dict(count=2, now=0, windows=[at(1, "foot", 0, 700, 60, 700, 420), at(2, "brave-browser", 1, 0, 0, 1536, 818)]))
            GLib.idle_add(lambda: bus.call_async("tv.bmcplus.Shell", "/Spaces", "tv.bmcplus.Spaces", "tell", "ss", (ticket[1], told), None, None) and False)
        return -1

    @dbus.service.method("org.kde.kwin.Scripting", in_signature="s", out_signature="b")
    def unloadScript(self, name): return True


DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
name = dbus.service.BusName("org.kde.KWin", bus)
Shots(bus, "/org/kde/KWin/ScreenShot2")
Scripts(bus, "/Scripting")
GLib.MainLoop().run()
