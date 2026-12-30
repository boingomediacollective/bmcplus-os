# Lock or erase a lost laptop

A founder does this from the Laptops page in BMC Hub. `docs/superpowers/specs/2026-12-30-lost-laptop-design.md` says how it works and why.

| File | What it does |
| --- | --- |
| `files/usr/lib/bmcplus/lost` | Root service: asks BMC+ for orders, locks, erases |
| `../../../services/bmcplus-tv/lost_laptops.sql` | What BMC+ needs: who may do what, and both confirmations |
| `shell/src/lost.*`, `shell/qml/LostFace.qml` | Joining, and the screen on a locked laptop |
| `shell/qml/HubLaptops.qml`, `HubLostForm.qml` | The page in BMC Hub |

It only runs when bmcOS is installed, or on a USB that saves. Tests need root and postgresql:

    python3 -B -m pytest tests/lost
    tests/lost/vm.py WORK nvme|usb|cut        # a virtual laptop with an encrypted drive, locked and then really erased. Each takes a few minutes; they can run side by side once the first has built its image
