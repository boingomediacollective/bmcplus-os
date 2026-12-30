# Crash reports and laptop health

**Asked for:** crash reports "Send to founders", shown in BMC Hub (Q71), and "PC health" for founders (Q29), in this version (2026-12-29 22:34 UTC).

**Goal:** a founder opens Laptops in BMC Hub and sees whether each laptop is well, and what crashed on it. Each laptop shows its own in Settings, under Health and reports.

**Must never happen:** a report with what someone was working on (file names, window titles, typed text, a copy of a program's memory), or a slow laptop because of this.

## Approaches

1. **A small root service, sending with the laptop's own key (chosen).** Notices crashes of everything, the desktop included, and works when nobody is signed in to BMC+. Uses the list of laptops that locking and erasing already has.
2. The desktop collects and sends. It can't report its own crash, or a laptop that stopped suddenly.
3. A service such as Sentry. Another company would get the reports, and it costs memory in every program.

## How it works

- `systemd-coredump` catches a crashing program, writes the names of the functions it was in to the journal, and keeps nothing else (`Storage=none`).
- `/usr/lib/bmcplus/health` looks at the journal every 5 minutes: crashed programs, bmcOS services that failed, programs stopped because memory ran out, and trouble in the kernel, the graphics or the drive. A note on the drive that is taken away at a normal shutdown shows when the laptop stopped suddenly.
- The same crash is one report with a count.
- It sends health every 30 minutes and new reports within 5, through `os_laptop_report`, which only accepts the laptop's own key.
- A founder ticks a report off as sorted. If it happens again it comes back.

## What a report holds

The program's name, what happened, function names, the bmcOS version, when, and how often. Health is numbers: battery, drive, space, memory, heat, firewall and defender. Settings shows the same words that are sent, and has a switch for reports and one for health.

## What it can't do

- Windows programs that crash inside the Windows layer aren't noticed.
- After a freeze it knows only that the laptop stopped suddenly, not why.
- Drives behind most USB adapters don't tell how worn they are.
- The live table needs Malakai's yes, after the one for `os_laptops`.
