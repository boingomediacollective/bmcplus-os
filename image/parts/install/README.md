# Installing bmcOS on the laptop

"Install bmcOS on this laptop" on the USB's start menu replaces whatever is on the laptop's own drive. It is a start mode of its own: the choice travels on the kernel's start line, and `/usr/lib/bmcplus/disk`, the only program that writes to built-in drives, isn't started while someone is just trying bmcOS.

| File | What it does |
| --- | --- |
| `files/usr/lib/bmcplus/disk` | Root service behind the screens: checks, erasing, encryption, copying, updating, recovery |
| `files/usr/lib/bmcplus/may-write` | Asked by the guard rule before a built-in drive may be written to |
| `files/usr/lib/bmcplus/keep.d/` | Folders that survive a restart on an installed laptop |
| `files/usr/lib/bmcplus/started-well` | Runs 20 seconds after the desktop appears and marks this copy as good |
| `files/usr/share/bmcplus/boot/` | The laptop's own start menu |
| `../../files/usr/share/initramfs-tools/scripts/bmcplus` | The first seconds: finds the USB or opens the encrypted drive |
| `shell/qml/LaptopCare.qml`, `LaptopPage.qml` | The installer and recovery screens, and the page in Settings |

## The drive afterwards

1. **Start**, 1 GB, readable by anyone: Ubuntu's signed shim and GRUB, a kernel for each copy of bmcOS, and `bmcplus/bootenv`.
2. **Recovery**, 6 GB, readable by anyone: a whole bmcOS that starts without the password but shows only the recovery screen.
3. **bmcOS**, the rest, LUKS2 with AES-XTS and Argon2id: `systems/a` and `systems/b` hold the same read-only `system.img` as the USB, `keep/` holds everything that lasts.

Updates write the copy that isn't in use. If a new copy fails to reach the desktop twice, the third start goes back to the last good one.

## Rules that must stay

- Erasing takes two yeses, checked in `disk` and not only on screen: the drive that was shown (place, serial, size and partition table), then the ticket from that yes with the typed word and a password.
- The files on the USB are read and compared before anything is erased, and read back from the drive after copying.
- Passwords and the recovery code go through pipes. They never reach a command line, a log or a file.
- The recovery code is the second key. Losing both the password and the code means the files are gone.

## Known limits

- The start partition isn't encrypted or signed as a whole. Someone who gets the laptop, changes its start files and gives it back unnoticed could catch the password the next time it is typed. A stolen laptop that stays gone gives nothing away.
- An image on a USB isn't signed by BMC+. Make sticks only with the USB maker app.

## Tests

    python3 -B tests/install/test_disk.py           # the rules, without a drive
    tests/install/drives.sh DIR                     # pretend laptop drive and Windows USB
    tests/boot/vm.py IMAGE OUT --secure --inner DIR/laptop.img --vars DIR/vars.fd --second DIR/windows.img
    tests/boot/vm.py IMAGE OUT --secure --inner DIR/laptop.img --vars DIR/vars.fd --no-stick
