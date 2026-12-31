# bmcOS, Founders Edition

bmcOS is the operating system of Boingo Media Collective, made for its two founders and nobody else. It has its own startup, setup, lock screen, desktop, dock and apps, on top of a Linux base.

> **Founders only.** This repository is private. Please don't make it public, and don't pass on its files, downloads or pictures.

![The bmcOS desktop with the BMC+ menu open](docs/pictures/desktop.jpg)

**On this page:** [Where it stands](#where-it-stands) · [Try it](#try-it) · [What's in it](#whats-in-it) · [Shortcuts](#shortcuts) · [Your data and safety](#your-data-and-safety) · [What we decided](#what-we-decided) · [How it works](#how-it-works) · [Build and test](#build-and-test) · [Publish a version](#publish-a-version) · [Words used here](#words-used-here)

## Where it stands

*As of December 29, 2026. Update this section when a piece is joined or a version comes out.*

- **Version you can download:** 0.1.0. It runs from a USB stick and proves the look and feel.
- **Code on this branch:** 0.1.1, not published. It adds real BMC+ sign-in, a stronger lock screen, dragging files, and Brave's own window buttons.
- **Being built now:** the full version, one piece at a time, each on its own branch.

| Piece | State | Branch |
| --- | --- | --- |
| Desktop, dock, top bar, setup, lock, small apps | Works in the virtual laptop | `claude/project-thread-tibw8w` (main line for now) |
| BMC+ sign-in | Built. Tested against a pretend BMC+, not the live one yet | same |
| USB maker for Mac | Works. Tested on a virtual disk | `claude/project-thread-63mami` |
| Windows programs (EXE) | In progress. Photoshop 2023 is the first target and hasn't been proven | `claude/windows-programs` |
| Shared drive | Built. Tested on real Windows and over the internet with pretend accounts, not on the home PC yet | `claude/project-thread-759moe` |
| BMC Hub | In progress | `claude/project-thread-9zumhk` |
| Messages, calls, screen sharing and helping, in BMC Hub | Built. Tested between two computers over the internet, not on real laptops with a camera yet | `claude/project-thread-73drob` |
| BMC+ Toolbox | In progress | `claude/project-thread-llfgmj` |
| Installing over Windows | Written, not tested | `claude/project-thread-jvwxo8` |
| Deep Settings, firewall and defender | Started, nothing pushed yet | |

**Known problems**

- Screen recordings came out black because the window manager leaves out the windows of the program that asks. That is fixed in the code, not yet tried on a real laptop.
- The dock hides only when a window fills the screen, so it can cover other windows. It will slide away whenever a window needs the space.
- Wi-Fi, sound, touchpad, brightness, sleep and speed can only be judged on a real laptop. The automatic tests use a virtual one.
- The Gateway laptops (Pentium Silver N5030, 4 GB of memory) are fine for building and testing bmcOS. They are too weak for DaVinci Resolve and for most Photoshop work.

## Try it

You need a Mac, one USB stick that can be erased, and a laptop to start from it.

1. Download `BMC-USB-Maker-0.1.0.dmg` from [the USB maker release](https://github.com/boingomediacollective/bmcplus-os/releases/tag/usb-maker-preview). You have to be signed in to GitHub. bmcOS is already inside.
2. Open the app. macOS blocks it the first time, because it has no Apple developer signature. Go to System Settings, Privacy & Security, and click **Open Anyway**.
3. Pick your stick and let the app write it. **Everything on that stick is erased.** The app reads it back at the end to check it.
4. In Windows on the laptop, plug in the stick and the charger. Open **Settings, Update & Security, Recovery**, and under Advanced startup click **Restart now**.
5. Choose **Use a device**, then pick the USB stick. Malakai started bmcOS on the Gateway this way on December 30, 2026. (F7 doesn't work there.)
6. Choose **Look around without signing in**, or set the laptop up. In the look-around mode the PIN is `1234`.

To get back to Windows, shut down, pull the stick out and turn the laptop on.

If the screen stays black, hold Space while it starts to open the boot screen and choose **Start with basic graphics**. The Windows key and B opens it too.

**What to expect from the USB:** it starts fresh every time. Files, settings, Wi-Fi passwords and your sign-in are gone after a restart. Copy anything you want to keep to another USB drive.

## What's in it

This describes the code on this branch. Where 0.1.0 differs, it says so.

### Starting and setup

![The first setup screen](docs/pictures/setup.jpg)

A BMC+ startup animation runs until the desktop is ready, with the "Premiere" orchestra sound. Setup then has six steps: check the laptop, sign in, choose a username, pick a PIN or password, choose the look, and choose what's in the dock.

The laptop check picks **Light** or **Full** effects. Light has the same design with still glass and quick motion. It is picked for laptops with little memory or a small processor, like the Gateway, and you can change it in Settings.

In 0.1.0, sign-in uses a test account that is shown on the screen.

### Desktop

- **Top bar:** BMC+ menu, search, power modes, notifications, Wi-Fi, sound, battery and clock.
- **Dock:** choose the apps, the size, and the bottom or left side. Drop a file or folder on it to keep it there (new since 0.1.0).
- **Widgets:** performance, exports, calendar, clock and notes. Drag them where you want them.
- **Nine backgrounds:** Sapphire, Platinum, Monolith, Silk, Eclipse, Deep glass, Formation, Pearl and Ice, plus your own pictures, in dark or light, with a choice of highlight color.
- **Search:** apps, settings, files and actions like Lock or Shut down.
- **Notifications:** pop-ups on the right, a list of recent ones, and Do not disturb.

### Apps

| App | What it does today |
| --- | --- |
| Files | Folders, USB drives, search, copy, move, rename, trash. Dragging to folders, the desktop, the trash, apps and the dock is new since 0.1.0. ZIP files aren't supported yet |
| Settings | Account, appearance, dock, widgets, sound, screen, touchpad, Wi-Fi, power, lock, shortcuts, about |
| Brave | The web browser, with its rewards, wallet, VPN, news and AI chat turned off |
| Text Editor, Photos, Player, Calculator, Terminal | Small everyday apps |
| Recorder | Screenshots and screen recording, with the microphone on its own track. See the known problem above |
| BMC Shared | The shared drive, inside Files. It needs BMC+ Share running on the home PC (`drive/`) |
| BMC Hub, BMC+ Toolbox, OBS, Photoshop | Icons only for now. Opening one says what it will do |
| DaVinci Resolve | Waits for a stronger laptop |

![Files, with a folder being kept in the dock](docs/pictures/files.jpg)

![Settings, on the Appearance page](docs/pictures/settings.jpg)

## Shortcuts

The full list is also in Settings, Keyboard shortcuts.

| Keys | What happens |
| --- | --- |
| Windows key | BMC+ menu |
| Windows key + S | Search |
| Windows key + E | Files |
| Windows key + I | Settings |
| Windows key + N | Notifications |
| Windows key + L | Lock |
| Windows key + D | Show the desktop |
| Windows key + Tab | Show all windows |
| Alt + Tab | Switch apps |
| Windows key + arrows | Left and right snap a window, up fills the screen, down minimizes |
| Alt + F4 | Close a window |
| Print Screen, or Windows key + Shift + S | Screenshot of a part |
| Windows key + Print Screen | Screenshot of everything |
| Windows key + Alt + R | Start or stop recording |
| Ctrl + Alt + T | Terminal |

On the touchpad, swipe three fingers up for all windows, down for the desktop, and left or right to switch apps.

## Your data and safety

![The lock screen](docs/pictures/lock.jpg)

**On the USB**

- bmcOS never writes to the laptop's own drives. They are made read-only as they appear, and hidden from Files. Every image test compares the built-in drive before and after.
- The system on the stick is read-only too. Everything you do lives in memory and disappears at shutdown.
- It starts with Ubuntu's signed boot files, so Secure Boot can stay on. The virtual laptop test runs with it on.

**Signing in and locking (0.1.1)**

- You sign in with your normal BMC+ account. Only accounts with the founder role (`admin`) get in.
- Your password is sent to BMC+ to sign in. The laptop never keeps the password itself: only a one-way hash for unlocking without internet, and a sign-in key that BMC+ can cancel.
- The PIN and password checks run in a separate service that apps can't read. After five wrong tries you wait 30 seconds, and the wait grows to 15 minutes.
- If you forget your PIN, use your BMC+ password. If you forget that, reset it on your phone and type the new one while the laptop is online.

**Before replacing Windows**

- Installing bmcOS on the laptop erases Windows and every file on it. That installer isn't in any published version yet.
- Make a Windows recovery stick first, on a second USB stick, and copy your files somewhere else.
- Photoshop isn't proven on bmcOS yet, so it may not run after you replace Windows. Try your must-have apps from the USB first.

**Still to do before the full version ships:** a full security scan of everything joined together.

**House rules**

- Never put passwords, recovery codes, private keys or service keys in this repository, even though it's private. The BMC+ app key in `session.cpp` is the public kind, and the server's own rules do the protecting.
- The live bmcplus.tv site and its database aren't changed without Malakai's yes.

## What we decided

| Subject | Decision |
| --- | --- |
| Who it's for | The two founders, one person per laptop. A staff edition is set aside |
| Name | bmcOS. The BMC+ name stays on the brand and its apps |
| Base | Linux. Windows programs run through a compatibility layer, and not every EXE can be promised |
| Kernel | Ubuntu's signed one for now, chosen while building. Our own would need extra Secure Boot steps on each laptop |
| Look | Dark glass, platinum icons, blue only for what's selected or active. Apps we install keep their own icons |
| Speed | If an effect is slow on the Gateway, it gets simpler there and stays full on stronger laptops |
| Habits | Windows shortcuts and touchpad gestures, window buttons on the right |
| AI | No AI assistant. The planned defender uses a small model that runs on the laptop |
| Shared drive | One folder on a drive at home. Nothing outside it can be reached |
| Lost laptop | Planned: encrypt, lock and erase, with a second confirmation before erasing |
| Crash reports | Sent to the founders, shown in BMC Hub with each laptop's health. Never file names or what was on screen. Each laptop can switch it off |
| Updates | Planned: one laptop first, then the other. Never a restart by itself |

The [bmcOS plan](https://claude.ai/artifact/9dxdqQ7WmqN24upF4vQ595) has all the answers and the reasons. It belongs to Malakai's Claude account, so ask for access if it doesn't open.

## How it works

From power on to desktop:

1. **GRUB** starts from the USB. It goes straight in, or shows our boot screen if you hold Space.
2. **The startup script** finds the stick, opens the compressed system read-only, and puts a memory layer on top.
3. **Plymouth** plays the startup animation while the system starts.
4. **KWin** starts as the window manager. It draws windows and blur, and owns the lock.
5. **`bmc-shell`** draws everything you see: background, top bar, dock, panels, setup and our apps. If it stops by accident, it comes back.

| Layer | Made of |
| --- | --- |
| Base | Ubuntu 26.04 packages, Linux 7.0, systemd |
| Windows and graphics | KWin on Wayland |
| Our desktop | C++20 and Qt Quick (QML) |
| Sound and recording | PipeWire |
| Wi-Fi | NetworkManager |
| Accounts | The existing BMC+ accounts in Supabase |

### Folders

| Folder | What is in it |
| --- | --- |
| [`shell/src/`](shell/src) | The C++ that talks to the system: files, sound, network, sign-in, recording |
| [`shell/qml/`](shell/qml) | Every screen and app. `Shell.qml` holds what's open and every saved choice, `Theme.qml` the colors and motion |
| [`shell/lockd/`](shell/lockd) | The service that keeps the PIN and password |
| [`shell/decoration/`](shell/decoration) | The title bar on windows |
| [`branding/`](branding) | Logo, backgrounds, icons, fonts and sounds. `build.py` turns them into the files bmcOS ships |
| [`image/`](image) | The system and the USB image. `packages.txt` lists what's installed, `files/` is copied over the system as it is |
| [`image/parts/`](image/parts) | Pieces that bring their own packages and system files. Its README explains how |
| [`tests/`](tests) | Logic tests, a pretend screen, and the virtual laptop |
| [`docs/`](docs) | The first version's build plan, and the pictures on this page |

### Where to change things

| To change | Go to |
| --- | --- |
| A screen or app | Its file in `shell/qml/` |
| The apps in the menu and dock | `apps` in `shell/qml/Shell.qml` |
| Colors and motion | `shell/qml/Theme.qml` |
| Backgrounds, icons or sounds | `branding/`, and `walls` in `Shell.qml` for the list of backgrounds |
| Shortcuts | `shell/src/desk.cpp` and `image/files/etc/skel/.config/kglobalshortcutsrc` |
| Installed Ubuntu packages | `image/packages.txt` |
| The boot screen | `image/menu.cfg` and `image/theme.txt` |

New files in `shell/src/`, `shell/qml/` and `tests/test_*.cpp` are picked up by themselves.

## Build and test

**The easy way is GitHub.** Open [Actions, bmcOS image](https://github.com/boingomediacollective/bmcplus-os/actions/workflows/os-image.yml), click **Run workflow** and pick the branch. It builds the image, starts it in a virtual laptop with Secure Boot on, clicks through the desktop, takes pictures, and fails if the built-in drive or the USB changed. Tick **Test only** for a quicker, larger image. The pictures are attached to the run as `pictures`.

**On your own Linux computer** you need root, docker, mtools, dosfstools and squashfs-tools:

    # LEVEL=3 before image/build.sh is quicker, BRAVE=0 leaves Brave out
    sudo image/build.sh out "$(cat VERSION)"
    sudo chown -R "$USER" out

The logic tests run as part of that build, and it stops if one fails. To start the image in a virtual laptop you also need QEMU, OVMF and Pillow for Python:

    python3 tests/boot/vm.py out/*.img shots --secure < tests/boot/tour.txt

`tour.txt` is the list of clicks, keys and pictures. Add to it when you add a screen.

**Testing sign-in without the live service:** `python3 tests/screen/pretend-bmc.py 8931` starts a pretend BMC+, and `BMC_API=http://127.0.0.1:8931` points the desktop at it. Only an address on the same computer is accepted. `tests/screen/session.sh` sets this up by itself.

## Publish a version

1. Raise the number in `VERSION` and in `shell/CMakeLists.txt`, so About shows the right one.
2. Run the **bmcOS image** workflow with **Share it as a release** ticked. It makes a release called `os-` and the number.
3. On the USB maker's branch, put that name in `usb-maker/os-release.txt` and push. GitHub builds a new DMG and replaces the one in the USB maker release.
4. Update [Where it stands](#where-it-stands).

Each file in a release has to stay under 2 GB, which is GitHub's limit.

## Words used here

| Word | Meaning |
| --- | --- |
| Branch | A separate copy of the code where one piece is worked on until it's ready to join |
| Image | The single file that holds all of bmcOS, ready to be written to a stick |
| Kernel | The core of the system that talks to the hardware |
| Release | A finished download on GitHub |
| Secure Boot | A laptop check that only starts systems with a trusted signature |
| Shell | Our desktop program, `bmc-shell` |
| Virtual laptop | A pretend laptop running inside a computer, used for tests |
| Wine | The layer that lets Windows programs run on Linux |
