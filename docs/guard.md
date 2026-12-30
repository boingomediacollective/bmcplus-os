# Firewall and defender

One service, `bmc-guard` (`guard/`, Rust, runs as root), and a page in Settings (`SetSecurity.qml`, class `Guard`).

## Firewall

The kernel's own nftables. `bmcplus-firewall.service` closes everything before any network starts; if the service never
runs, it stays closed. Then `bmc-guard` puts its own rules in place (`guard/src/fire.rs`):

| Where | What gets in |
| --- | --- |
| Everywhere | Replies to what the laptop asked for, and what a network needs to work (address, router) |
| Networks marked as home | Also device discovery (mDNS 5353), LocalSend (53317), the phone camera's page (53318, only answers while it is on), and SSH (22) while "Sign in from another computer" is on |
| Ports opened by hand | On every network |
| "Block everything" on | Only the first row |

The shared drive's private link and updates need no hole, because the laptop starts those connections itself. A network
counts as a stranger's until someone answers the pop-up. Wi-Fi without a password can't be marked as home.

## Defender

Looks at a file when it was just saved, and again before it runs. Only kinds that can do harm: Windows and Linux programs,
scripts, PDFs, installers and archives. Videos, music and pictures are never read, so exports aren't slowed.

1. **Known harmful files.** ClamAV's exact fingerprints, fetched once a day by `bmcplus-guard-list.service` and turned into
   one sorted file that is searched on the drive (`list.rs`). ClamAV itself would need over 1 GB of memory. Its *patterns*
   are not used, so this finds exact copies, not changed ones.
2. **Learned model, the "AI".** EMBER2024, a small decision-tree model that others trained on millions of harmful and harmless
   files. It measures 2,568 things about a Windows program and says how much it looks like a harmful one. It runs on the
   laptop and sends nothing anywhere. `guard/tests/compare.py` checks our measurements against the original code.
3. **Files being scrambled.** A program that turns 12 personal files into noise within a minute is paused, with everything it
   started, and the person is asked.

| Verdict | What happens |
| --- | --- |
| On the list, or the model is very sure | Set aside in `/var/lib/bmcplus/guard/aside`, where nothing can run it. Can be put back |
| The model is very sure, inside an installed Windows program | Reported and won't open, but not moved |
| The model isn't sure | Nothing until someone opens it; then it is held back and the person decides |

Lowering protection (turning something off, opening a port, unblocking, putting back, allowing) takes the PIN or password, checked by the
lock's keeper, so a harmful program can't do it.

Files are read by a separate process that owns nothing and may only read and answer (`judge.rs`). It leaves when idle, so
the model's memory is only borrowed.

### How often it is wrong about harmless programs

Measured on GitHub ("Defender check") with 1,223 programs and parts from 26 well-known installers, such as OBS, Blender, HandBrake
and Krita. None was set aside (limit 0.999). One, AutoHotkey, would be held back with a question (limit 0.95). A 100 MB
program took 0.9 s and 113 MB of memory on GitHub's machine; the Gateway will be slower. The other EMBER2024 models
weren't better: the .NET one was wrong 52 times.

The list, built by the real service from ClamAV's files that day, held 3.2 million fingerprints, took 29 MB (plus 113 MB for
ClamAV's own files) and called none of the 1,223 harmful.

### What it can't do

- It misses things. The model's makers measured 94.5% found when 1% of harmless files may be flagged; our limit is stricter,
  so it finds less than that. New kinds of harmful programs are the hardest. We never tested it with real harmful files.
- It doesn't look inside archives, follow what a program does (except scrambling), or check web pages.
- If a file takes too long to check, it is let through.
- From the USB the list is only used when there is room on the stick or saving is on. Settings says so.

## Tests

    cargo test --release                                  # in guard/
    sudo python3 guard/tests/live.py BMC_GUARD            # the real service, with harmless stand-ins
    sudo sh guard/tests/fire.sh BMC_GUARD                 # two pretend laptops on one cable
    guard/tests/false-alarms.sh BMC_GUARD WORK            # about 30 harmless Windows installers; also on GitHub, "Defender check"
    tests/boot/defender.txt                               # in the virtual laptop

`bmc-guard check FILE` ends with 0 when a file may open and 10 when not, with one sentence for the person.
