# Lock or erase a lost laptop

**Asked for:** "Encrypt, lock and erase" with a second confirmation before erasing (Q24), in this version ("no plan for later", 2026-12-29 22:34 UTC).

**Goal:** a founder opens BMC Hub on any bmcOS laptop, picks the lost one, and locks it with a message or erases it. A bmcOS USB that saves its data counts as a laptop too.

**Must never happen:** an erase nobody confirmed, a founder shut out of their own laptop, or the Hub saying "erased" when it isn't.

## Approaches

1. **A small root service on the laptop that asks BMC+ for orders (chosen).** Works while the screen is locked, when nobody is signed in to BMC+, and can't be stopped by whoever holds the laptop. Uses the database BMC+ already has.
2. The desktop asks. Simpler, but a locked or signed-out desktop isn't asking, and the person holding the laptop controls it.
3. A paid device-management service. Costs money and puts someone else in charge of erasing.

## How it works

- **Joining.** `/usr/lib/bmcplus/lost` makes an id and a 256-bit key that only root can read. The desktop, signed in as a founder, gives BMC+ the id and the key's fingerprint. The service then checks in every minute, every 15 seconds while locked, and right after waking up.
- **Lock.** The answer "lock" is written down first, so it survives a restart without internet. The screen locks, bmc-lockd refuses every PIN and password, the BMC+ sign-in on that laptop is dropped, and the screen shows the founder's message. It opens again when a founder types their BMC+ password, on the laptop itself or in the Hub, and then asks for the usual PIN.
- **Erase.** All key slots are destroyed and the whole header area is overwritten and read back, which makes every file unreadable whatever the password. BMC+ is told only after that check. Then the rest of the partition is discarded and the laptop turns off. Once begun it carries on after a restart, without internet.
- **Two confirmations, checked by the database and not only on screen:** first the founder's BMC+ password, typed within the last 10 minutes, which gives a ticket. Then the ticket with the laptop's name typed out, within 10 minutes, by the same founder.
- Until the laptop picks an erase up it can be called off.

## What it can't do (said in the Hub too)

- A laptop that is off, asleep or offline gets the order when it is next on and online. While it is off its files are encrypted and need the startup password.
- A thief can still wipe the laptop and use it. They get no files.

## Threats considered

| Who | What stops them |
| --- | --- |
| Someone with a founder's open laptop | Erasing and unlocking need the BMC+ password again |
| Someone on the internet | A laptop only answers to its own key; founders are checked by `is_admin()`; keys are stored as fingerprints |
| Someone on the same Wi-Fi | HTTPS with the certificate checked, no redirects, one fixed address |
| A full drive, a program that hangs, or a power cut | The lock and the erase go on without what failed; the service always starts again |
| An app on the laptop | The service, its key and its files belong to root; the desktop can only ask it to check in |
| Someone who takes over a founder's BMC+ account, with its password | Can erase both laptops. Backups on the shared drive are the answer to that |

## Pieces

`services/bmcplus-tv/lost_laptops.sql` (needs Malakai's yes), `image/parts/lost/`, `shell/src/lost.*`, `shell/qml/LostFace.qml`, `HubLaptops.qml`, `HubLostForm.qml`, a check in `bmc-lockd`. Tests: `tests/lost/`, `tests/test_lost.cpp`, and a virtual laptop with an encrypted drive that is really erased.
