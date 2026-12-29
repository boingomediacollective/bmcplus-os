# BMC+ USB Maker

A Mac app that erases one USB stick and writes bmcOS to it. It ships as a DMG, for macOS 13 and later, on Apple and Intel Macs.

## How it works

1. **Finds sticks.** `DiskWatcher` lists disks through DiskArbitration, and `DiskPolicy` decides which may be erased. Only whole, external, removable USB disks up to 300 GB qualify. The Mac's own disks and disk images are never shown. External drives are shown greyed out, with the reason.
2. **Checks the OS file** against its SHA-256 before anything is erased.
3. **Checks the stick again**, before and after the password prompt. Each plug-in has its own id, so a stick that was swapped is refused even if it has the same disk name.
4. **Opens one device.** Apple's `authopen` asks for the password and returns access to that device only. The app never runs as an administrator and installs no helper.
5. **Writes, reads back and compares.** The start of the disk is written last, so an interrupted stick is blank rather than half working. macOS is kept from mounting the stick until it is ejected.

## The OS image

A raw disk image named `bmcos-<version>-x86_64.img` (the older `bmcplus-os-` prefix works too), with a `.json` of the same name beside it:

```json
{"name": "bmcOS", "version": "0.1.0", "file": "bmcos-0.1.0-x86_64.img", "size": 123, "sha256": "..."}
```

Pack it inside the app with `scripts/build-app.sh <folder>`. On GitHub, `os-release.txt` names the release to take it from: change that line and push to ship a new OS. An app built without an image asks for the file.

## Build and test

Needs a Mac with Xcode, and `pip install dmgbuild` for the DMG.

- `swift test` runs the unit tests.
- `scripts/ci-write-test.sh` runs the real write path on an attached disk image. For CI only, because it lets `authopen` skip the password.
- `swift run usbmaker-snapshots Resources shots` saves a picture of every screen.
- `scripts/build-app.sh` makes `build/BMC-USB-Maker-<version>.dmg`.

The app has a local signature, so macOS asks before the first open. Set `SIGN_IDENTITY` to a Developer ID to change that; it then also needs notarizing.
