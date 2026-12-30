# Crash reports and laptop health

Founders see both in BMC Hub, on the Laptops page. Each laptop shows its own in Settings, Health and reports. `docs/superpowers/specs/2026-12-30-crash-reports-and-health-design.md` says how it works, why, and what a report never holds.

| File | What it does |
| --- | --- |
| `files/usr/lib/bmcplus/health` | Root service: reads the journal and the laptop, keeps reports, sends them |
| `files/etc/systemd/coredump.conf.d/` | Never keep a copy of a crashed program's memory |
| `../../../services/bmcplus-tv/laptop_health.sql` | What BMC+ needs, after `lost_laptops.sql` |
| `shell/src/health.*`, `shell/qml/SetHealth.qml` | The page in Settings |
| `shell/qml/HubHealth.qml`, `health.js` | The part in BMC Hub, and all the wording |

Tests (the first needs root and postgresql, the second docker and qemu):

    python3 -B -m pytest tests/health
    tests/health/vm.py WORK        # real crashes in a virtual laptop
