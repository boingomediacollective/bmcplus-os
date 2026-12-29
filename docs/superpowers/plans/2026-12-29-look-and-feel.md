# BMC+ OS stage 1, look and feel: implementation plan

**Goal:** A USB image that starts on the Gateway GWTN156-11BL into the BMC+ boot screen, startup animation, sign-in, glass desktop, dock and top bar.

**Architecture:** Ubuntu 26.04 packages as the base, with its signed boot files so Secure Boot can stay on. KWin draws and manages windows; our own Qt Quick shell draws everything Malakai sees. The whole system is one read-only squashfs on a single FAT32 partition, with a memory-only layer on top, so nothing is remembered.

**Tech stack:** Linux 7.0, GRUB, Plymouth, systemd, KWin 6.6 (Wayland), Qt 6.10 / QML / C++20, LayerShellQt, PipeWire, NetworkManager.

**Spec:** BMC+ OS plan (Claude Doc) through Q110, and the design board, page "Design 1, refined".

## Global constraints

- Target: Pentium Silver N5030, 4 GB memory, UHD 605, 1920x1080. Speed wins over effects (Q110).
- The USB starts fresh every time (Q100). It never writes to the laptop's own drives.
- Test account only (Q99). No connection to live BMC+ accounts.
- Window buttons on the right (Q103). Touchpad like Windows (Q108). Windows keyboard shortcuts (Q49). The key is called the Windows key.
- Startup animation has a loading circle and ends as soon as the system is ready (Q101, Q102).
- Dock apps are picked in setup (Q104). Dark by default, light available (Q41). Platinum, with blue only for selected or active (Q78).
- No sample data dressed up as real: every number on screen is measured. Apps from later stages say which stage they arrive in.

## Review focus

1. Machine without Wi-Fi, battery, sound or backlight: the item hides or says so; nothing crashes.
2. Wrong password, wrong PIN, empty fields, username with odd characters: clear message, no way past.
3. Small, tall or scaled screens (1366x768, 1920x1080, 2560x1440): panels stay on screen.
4. USB slow to appear, or pulled out: the start waits for it, and says what to do if it never shows.
5. Laptop drives with Windows on them: never mounted, never written.

## Files

| Path | Responsibility |
|---|---|
| `branding/` | Logo, wallpapers, icons, fonts, and `build.py` which makes the pictures, startup frames and sounds |
| `shell/src/` | C++ services: system readings, network, sound, windows, account, power |
| `shell/qml/` | Everything drawn: setup, desktop, bars, panels, lock, app windows |
| `shell/decoration/` | KWin title bar plugin with the BMC+ look |
| `image/` | Package list, files copied into the system, USB image build |
| `tests/` | Unit tests, screen tests, and a start-up test in a virtual laptop |

## Tasks

- [ ] 1. `branding/build.py`: logo, wallpapers, icons, Plymouth frames, sounds
- [ ] 2. Shell services with unit tests for account rules, readings and parsers
- [ ] 3. Setup screens, sign-in, lock screen
- [ ] 4. Desktop: wallpaper, top bar, widgets, dock, menu, search, power, notifications, trash
- [ ] 5. App windows: Settings and stage notes; title bar plugin; Windows shortcuts and touchpad swipes
- [ ] 6. Image: packages, start-up services, drive protection, GRUB boot screen, Plymouth theme
- [ ] 7. Start-up test in a virtual laptop, with and without Secure Boot; measure memory and time
- [ ] 8. Mac guide, release, pull request
