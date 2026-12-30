# Installing, saving on the USB, and updates

"Install bmcOS on this laptop" on the USB's start menu replaces whatever is on the laptop's own drive. It is a start mode of its own: the choice travels on the kernel's start line, and `/usr/lib/bmcplus/disk`, the only program that writes to built-in drives, refuses anything about them unless bmcOS was started that way.

| File | What it does |
| --- | --- |
| `files/usr/lib/bmcplus/disk` | Root service behind the screens: checks, erasing, encryption, copying, updating, recovery |
| `files/usr/lib/bmcplus/updates` | Finds and downloads new versions from the GitHub repository; used by `disk` |
| `files/usr/lib/bmcplus/may-write` | Asked by the guard rule before a built-in drive may be written to |
| `files/usr/lib/bmcplus/keep.d/` | Folders that survive a restart, on an installed laptop and on a USB that saves |
| `files/usr/lib/bmcplus/started-well` | Runs 20 seconds after the desktop appears and marks this copy as good |
| `files/usr/share/bmcplus/boot/` | The laptop's own start menu |
| `../../files/usr/share/initramfs-tools/scripts/bmcplus` | The first seconds: finds the USB or opens the encrypted drive |
| `shell/qml/LaptopCare.qml`, `LaptopPage.qml`, `UpdatePage.qml` | The installer, USB and recovery screens, and the pages in Settings |

## The drive afterwards

1. **Start**, 1 GB, readable by anyone: Ubuntu's signed shim and GRUB, a kernel for each copy of bmcOS, and `bmcplus/bootenv`.
2. **Recovery**, 6 GB, readable by anyone: a whole bmcOS that starts without the password but shows only the recovery screen.
3. **bmcOS**, the rest, LUKS2 with AES-XTS and Argon2id: `systems/a` and `systems/b` hold the same read-only `system.img` as the USB, `keep/` holds everything that lasts.

Updates write the copy that isn't in use. If a new copy fails to reach the desktop twice, the third start goes back to the last good one.

## A USB that saves

The USB maker writes one part. "Save on this USB" adds two after it, on a stick of 16 GB or more, and never changes the first:

1. What the USB maker wrote. Always starts.
2. Newer versions, 5 or 6 GB, readable by anyone: `systems/`, a kernel for each, and `bmcplus/bootenv`.
3. What is saved, LUKS2 like on a laptop, with the same kept folders and its own recovery code.

"Start fresh, without saving" on the start menu leaves part 3 closed. Writing the stick again with the USB maker erases all of it.

What a running bmcOS can look at:

| File | Means |
| --- | --- |
| `/run/bmcplus/live` | Started from a USB or from recovery |
| `/run/bmcplus/kept` | What you do survives a restart (`Laptop.kept`) |
| `/run/bmcplus/space` | `disk`, `kept` (on the USB) or `memory`: where `/var/lib/bmcplus/space` lives |

## New versions

They are the `os-<version>` releases of this private repository. Each laptop signs in to GitHub once, with a code typed on a phone, through the GitHub App "bmcOS updates" (its public client id is in `files/usr/share/bmcplus/updates.json`). The key can only read this repository, and only root can read the key.

- A **pre-release** goes only to the laptop signed in as the repository's owner. Untick "Set as a pre-release" to give it to everyone.
- `disk` downloads the USB image, compares it with GitHub's own SHA-256, and puts it in the copy that isn't running. The next restart uses it.
- A version that fails to start twice is remembered and not offered as a pop-up again.
- Five minutes after a good start, the recovery partition gets the new version too.

## Rules that must stay

- Erasing takes two yeses, checked in `disk` and not only on screen: the drive that was shown (place, serial, size and partition table), then the ticket from that yes with the typed word and a password.
- The files on the USB are read and compared before anything is erased, and read back from the drive after copying.
- On a USB, `disk` works only on the stick bmcOS started from, found through its id and only on the USB bus.
- `updates` never takes an address, a version or a file from the screens, and never sends the key anywhere but GitHub.
- Passwords and the recovery code go through pipes. They never reach a command line, a log or a file.
- The recovery code is the second key. Losing both the password and the code means the files are gone.

## Known limits

- The start partition isn't encrypted or signed as a whole. Someone who gets the laptop, changes its start files and gives it back unnoticed could catch the password the next time it is typed. A stolen laptop that stays gone gives nothing away.
- An image on a USB isn't signed by BMC+. Make sticks only with the USB maker app.
- Who can publish a release in the repository can put software on both laptops. Keep that account safe, with two-step sign-in.

## Tests

    python3 -B tests/install/test_disk.py           # the rules, without a drive
    python3 -B tests/install/test_updates.py        # new versions, against a pretend GitHub
    tests/install/drives.sh DIR                     # pretend laptop drive and Windows USB
    tests/boot/vm.py IMAGE OUT --secure --inner DIR/laptop.img --vars DIR/vars.fd --second DIR/windows.img
    tests/boot/vm.py IMAGE OUT --secure --inner DIR/laptop.img --vars DIR/vars.fd --no-stick
