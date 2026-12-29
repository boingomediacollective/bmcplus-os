# Layout of the DMG window, read by dmgbuild.
import os

app = defines["app"]  # noqa: F821 (dmgbuild provides it)
name = os.path.basename(app)
format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents/Resources/AppIcon.icns")
background = "Resources/dmg-background.png"
window_rect = ((200, 160), (640, 420))
default_view = "icon-view"
icon_size = 128
text_size = 13
icon_locations = {name: (170, 200), "Applications": (470, 200)}
