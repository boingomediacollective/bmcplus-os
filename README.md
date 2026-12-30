[# bmcOS

The Founders Edition of bmcOS: its own startup, setup, lock screen, desktop, dock and apps on a Linux base (Ubuntu 26.04 packages, KWin, Qt Quick). From a USB stick it starts fresh every time and never writes to the laptop's own drives. It can also be installed in place of Windows: see `image/parts/install/README.md`.

| Folder | What is in it |
| --- | --- |
| `shell/` | The desktop. `src/` talks to the system, `qml/` is every screen and app, `decoration/` is the window title bar |
| `branding/` | Logo, backgrounds, icons, fonts and sounds. `build.py` turns them into the files the OS ships |
| `image/` | The system and the USB image. `files/` is copied over the system as it is |
| `tests/` | `test_core.cpp` checks the logic, `screen/` drives the desktop on a pretend screen, `boot/` starts the image in a virtual laptop |

Make an image (needs root, docker, mtools, dosfstools, squashfs-tools):

    image/build.sh out            # LEVEL=3 is quicker, BRAVE=0 leaves Brave out

Start it in a virtual laptop and take pictures:

    tests/boot/vm.py out/*.img shots --secure < tests/boot/tour.txt

The "bmcOS image" workflow does both. Run it with "Share it as a release" ticked to publish the version in `VERSION` for the USB maker app.

`shell/src/session.*` is the one connection to BMC+ accounts. Set `BMC_API=http://127.0.0.1:PORT` to use a pretend one while testing. Pieces that add packages or system files go in `image/parts/`.
](https://github.com/boingomediacollective/bmcplus-os/tree/claude/project-thread-c1dskp)
