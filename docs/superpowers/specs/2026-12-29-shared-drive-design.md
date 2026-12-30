# The shared drive

One folder on an external drive in a Windows PC at home, open to both founders from anywhere, and nothing else on that PC. Malakai's rules: "we shouldnt be able to leave that folder but we can make folders in that folder, and upload to it"; from anywhere over a private, encrypted link; both signed in to BMC+; warn and keep both when two people change one file; shared trash for 30 days; keep the files we choose; Files shows shared and local storage; big files go here by default. The PC stays Windows 10 or 11 and isn't always on.

## Approaches

| | Good | Why not |
| --- | --- | --- |
| Windows file sharing through a VPN | Nothing to write | Puts the PC on a network with the laptops, a third-party account, no shared trash, no "keep both" |
| A sync program (both laptops hold everything) | Works offline | 128 GB laptops can't hold the drive |
| **Our own small app, talking directly to the laptops** (picked) | Only ever knows one folder, opens no port, our rules for trash and clashes | We write and test it |

## Parts (`drive/`, Rust)

- **core**: names, the confined folder, messages, link codes, the host side and the laptop side.
- **host**: "BMC+ Share" for the Windows PC. A window and tray icon, plus a separate worker process that does the networking and files inside a Windows sandbox (AppContainer) that is given the shared folder and nothing else.
- **laptop**: `bmc-drive`, a background program in bmcOS. Shows the drive as a normal folder, `~/Shared`, and answers the desktop on a local socket.

## The link

- iroh (QUIC, TLS 1.3). Each side is known by its own key, and both ends are checked on every connection. Traffic is encrypted end to end.
- The PC only dials out. No port is opened and the router isn't changed. The two find each other, and fall back to passing encrypted traffic, through iroh's free public relays. Those are meant for hobby use, have no uptime promise and can see that two addresses talk, but not what is said. The relay address is a setting, so our own can replace them.
- **Two locks.** A laptop must have been linked with a code shown on the PC, *and* the person must be signed in to the BMC+ account that laptop was first used with. The PC asks Supabase who a token belongs to; it changes nothing there. No linked key, no reply at all.
- **Link code**: 16 characters (80 random bits), 15 minutes, once. Both sides stretch it (Argon2id) into a meeting address and a separate proof key, so someone who sees the address can't use it. For the test USB, which forgets everything, a code can be made to last 7 days.

## The folder

On the chosen drive: `BMC+ Shared/Files` (what people see) and `BMC+ Shared/System` (uploads in progress, trash, who changed what). `System` is outside the shared folder, so no request can name it.

- Paths are lists of plain names. `..`, drive letters, `:`, device names and anything Windows treats specially are refused, then the open itself is confined with cap-std. Links and junctions are never followed or shown.
- Saving goes to `System` first and moves into place when complete, so a dropped connection never leaves half a file.
- A save says which version it started from. If the file has changed since, the newer one stays and the save becomes "Name (Sam's version).ext". Both people are told. Replacing a version somebody else saved puts theirs in the trash.
- Delete moves to the trash. Either founder can put things back. Only the PC can empty it early, so a stolen laptop can't destroy files. After 30 days it goes by itself.
- Uploads stop before the drive has less than 1 GB free.

## On the laptop

- Reads fetch 1 MB pieces ahead of the player, with a small memory limit. Writes are sent as they are made, so a big video needs no room on the laptop.
- Short drops (up to about 30 s) are ridden out. After that every call fails at once instead of freezing the app.
- "Keep on this laptop": chosen files and folders are copied, kept fresh, and can be opened (not changed) when the drive is off.

## Backups

- **On both laptops.** Either founder marks a folder "Back up on both laptops". The mark lives on the drive, and both laptops keep a copy. Files over 500 MB are left out, and a tenth of the laptop's disk always stays free. Not on the USB, which has little room.
- **A second drive on the PC.** `BMC+ Backup/Files` is the folder as it is, copied a minute after things go quiet and at least every 15 minutes. Whatever a copy replaces or removes waits in `BMC+ Backup/Older` for 30 days. A missing or swapped shared drive is never read as "everything was deleted": the copy only runs while the drive's own name tag is there, before and after.
- **When the drive breaks.** The PC fills a new one from the backup and gives it the old name tag, so the laptops just go on. Without a second drive, a laptop that sees a different drive keeps its copies and offers to put them on the new one.

## Not in this version

Changing kept files while the drive is off, updating the Windows app by itself, a signed Windows installer (needs a paid certificate).

## Threats considered

| Who | What stops them |
| --- | --- |
| Someone on the internet | No open port; unknown keys are dropped before any request is read |
| Someone who sees the link code's address | Proof key from the code itself |
| A relay | Sees only encrypted traffic |
| A stolen laptop | Unlink it on the PC; signing out everywhere on BMC+ stops it within the hour; it can't empty the trash |
| A hostile or infected linked laptop | Can only reach the one folder; deletions and overwrites of others' work stay in the trash; limits on size, requests and room |
| A bug in our own network code | The worker runs in a sandbox that can't open other files on the PC. On a drive formatted as exFAT (which has no permissions) it could open the rest of that drive, so give the shared drive its own disk or use NTFS |
| A link or junction placed in the folder | Refused, and not followed |

Known limit: the PC receives a founder's short-lived BMC+ token to check it, so the PC has to be trusted by both.
