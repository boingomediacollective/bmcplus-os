# Phones on bmcOS

**Asked for:** files between phone and laptop over Wi-Fi through an app like LocalSend (Q34), and the phone as a webcam in calls, OBS and Brave (Q79). In this version (2026-12-29 22:34 UTC).

**Goal:** open Phones on the laptop. Drop a file on a phone, or say yes to one that arrives. Turn on Phone camera, point the phone at the square code, and the phone is a camera in every app.

**Must never happen:** a file saved that nobody said yes to, a file landing outside the chosen folder, or the phone's picture reaching anyone but this laptop.

## Approaches

Sending files:

1. **Speak LocalSend's own language from a small program of ours (chosen).** The phone uses the free LocalSend app for iPhone and Android. The laptop needs no extra app, about 5 MB, and it looks like bmcOS.
2. Ship the LocalSend app. Hundreds of MB with what it needs, a second look, and always open to receive.
3. A web page for files. Nothing to install on the phone, but no way to send *to* a phone without opening the page first.

Camera:

1. **A page the phone opens from the laptop (chosen).** Nothing to install, no watermark, works on iPhone and Android, and the picture never leaves the Wi-Fi. The phone warns once that it doesn't know the laptop.
2. A phone app such as DroidCam. Ads or a paid version for HD, and its own driver.
3. Video calls' way of sending (WebRTC). Copes better with bad Wi-Fi, but adds a large library that reads what strangers send. The page can move to it later.

## How it works

`bmc-phone` (`phone/`, Rust) runs as the person, started by the desktop, and talks to it in lines of JSON.

- **Files:** LocalSend protocol 2, port 53317, encrypted. A file is written under a hidden name, checked for size and checksum, then given a free name in Downloads. The defender sees it like any download.
- **Camera:** port 53318, open only while Phone camera is on. The address in the square code holds a 128-bit key that changes every time. One phone at a time. The phone packs the picture as H.264, or VP8 or JPEG when it can't. `ffmpeg` unpacks it in a box without network or files, and `bmc-phone` writes 1280x720 pictures into "Phone camera".
- **The camera itself** is v4l2loopback, which Ubuntu builds and signs with its kernel. It is already part of the kernel packages bmcOS ships, so Secure Boot accepts it and it adds nothing to the download.
- **Firewall:** both ports on home networks only.

## Threats considered

| Who | What stops them |
| --- | --- |
| Someone on the same Wi-Fi sending junk | Every file needs a yes; one question at a time; a locked laptop says no by itself |
| A phone that lies about names or sizes | Names lose their folders' tricks (`..`, `/`, hidden); a file stops at the size it announced; never over an existing file |
| Someone on the same Wi-Fi opening the camera page | They need the key from the screen |
| Harmful video from a phone | Unpacked in a box with no network, no files and little memory |
| Someone in the middle of a home network | The laptop checks a phone's certificate against the one it announced. The announcement itself isn't protected, which is how LocalSend works; the camera page's warning can't tell our laptop from an impostor either. Only for networks marked as home |

## What it can't do

- The phone's screen must stay on and the page open while it is a camera.
- Sound comes from the laptop's microphone, not the phone's.
- Not tried on a real iPhone or Android phone by Claude, only with the real LocalSend app on a computer and a pretend phone in Chromium.
