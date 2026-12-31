# BMC Hub: messages, calls, screen share and helping

**Asked for** (Malakai, 2026-12-29 22:34 UTC): "no plan for later, implement the chat, calls and screen share in the hub full management there". Remote help was Q69: "Yes, when they accept".

## What it does

- **Link once.** One laptop shows a code, the other types it. After that they find each other by themselves.
- **Messages.** Text, replies, reactions, edit, delete for both, files of any size, pictures shown in place, and things from BMC+ (a show, live, script or location) that open in the Hub. Messages written while the other laptop is off arrive when both are on.
- **Calls.** Voice or video, ringing on top of everything, camera, microphone and speaker choice, keeps going when the Hub is closed.
- **Screen share.** A screen or one window, with or without the computer's sound.
- **Helping.** One founder uses the other's mouse and keyboard, only after a yes on that laptop, each time, with a bar on top that stops it.

## Approaches

| Way | For | Against |
| --- | --- | --- |
| **Straight between the laptops (picked)** | Nothing on bmcplus.tv changes, nothing to pay, nobody in the middle can read it. The shared drive already works this way | Messages wait until both laptops are on |
| Tables on bmcplus.tv | Messages arrive while the other laptop is off | A change to the live database, which needs Malakai's yes; calls still need a second way |
| A paid call service | Good on any network | Costs money every month, and calls go through someone else |

## Parts

- `talk/` is `bmc-talk`, a program of its own in Rust. It holds the link (iroh 1.7), the conversation, files, and sound and picture (GStreamer). The desktop starts it when a founder is signed in and talks with it in lines of JSON on its input and output. A crash in it ends a call, never the desktop.
- `shell/src/talk.*` starts it, keeps the conversation for the screens, puts pictures on screen from shared memory, hands over the window manager's screen picture, and moves the pointer for a helper.
- `shell/qml/HubTalk.qml` is the page, `Talk*.qml` the call window, the ringing panel and the bar.

Sound is Opus with echo and noise removed. Picture is H.264, made by the processor: the graphics chip's encoder gives black pictures on some laptops. Lost pieces are asked for again, and the picture gets smaller when the connection or the laptop can't keep up, so talking always goes first.

## Who can do what

- A laptop is known by its own key, which never leaves it. Every connection proves that key; only the one linked laptop gets in. Linking needs the code: 78 random bits, good for ten minutes and five tries.
- Encrypted from laptop to laptop. When no straight way exists it goes through iroh's free public relays, which see only scrambled data and both internet addresses.
- Everything that arrives is checked for size and shape. File names lose their folders. A laptop can only ask for files that were put in a message to it.
- Pointer and keys from the other side are dropped unless this laptop's own person said yes in this call. Locking, ending the call, losing the connection or pressing Stop ends it, and a new yes is needed.
- "Remove this laptop" cuts the other one off at once.
- Not covered: someone who already uses the unlocked laptop. The conversation lies in the founder's own folder, encrypted only when the laptop's drive is.
