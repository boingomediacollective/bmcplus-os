"""The service on the laptop: what becomes a report, what stays out of it, what is sent and when."""
import http.server, importlib.machinery, importlib.util, json, os, pathlib, sys, threading, time
import pytest

PARTS = pathlib.Path(__file__).resolve().parents[2] / "image/parts"
os.environ["BMC_LOST_FILE"] = str(PARTS / "lost/files/usr/lib/bmcplus/lost")
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("health", str(PARTS / "health/files/usr/lib/bmcplus/health"))
health = importlib.util.module_from_spec(importlib.util.spec_from_loader("health", loader))
loader.exec_module(health)

STACK = """Process 812 (bmc-shell) of user 1000 dumped core.

Module libQt6Core.so.6 from deb qt6-base-6.10.2-5.amd64
Stack trace of thread 812:
#0  0x00007f1f2b2a1b7c n/a (libQt6Core.so.6 + 0x2a1b7c)
#1  0x000055d0c0de1234 _ZN5Files4openERK7QString (/usr/bin/bmc-shell + 0x81234)
#2  0x00007f1f2a02a1ca __libc_start_main (libc.so.6 + 0x2a1ca)

Stack trace of thread 815:
#0  0x00007f1f2a11b4fd __poll (libc.so.6 + 0x11b4fd)
ELF object binary architecture: AMD x86-64"""


def crash(at=1_800_000_000, **more):
    return {"__CURSOR": f"c{at}", "__REALTIME_TIMESTAMP": str(at * 1_000_000), "MESSAGE_ID": health.CRASHED, "MESSAGE": STACK, "_SYSTEMD_UNIT": "systemd-coredump@3-812.service",
            "COREDUMP_COMM": "QSGRenderThread", "COREDUMP_EXE": "/usr/bin/bmc-shell", "COREDUMP_SIGNAL_NAME": "SIGSEGV"} | more


def failed(unit, result="exit-code", **more):
    return {"__REALTIME_TIMESTAMP": "1800000000000000", "MESSAGE_ID": health.FAILED, "_PID": "1", "UNIT": unit, "UNIT_RESULT": result} | more


def kernel(message):
    return {"__REALTIME_TIMESTAMP": "1800000000000000", "_TRANSPORT": "kernel", "MESSAGE": message}


# ---- what becomes a report

def test_a_crashed_program_is_named_with_its_functions():
    r = health.report(crash(), "0.2.0")
    assert (r["kind"], r["program"], r["what"], r["version"], r["at"]) == ("program", "bmc-shell", "SIGSEGV", "0.2.0", 1_800_000_000)
    assert r["trace"].split("\n") == ["libQt6Core.so.6 + 0x2a1b7c", "_ZN5Files4openERK7QString (bmc-shell)", "__libc_start_main (libc.so.6)"]


def test_folders_and_command_lines_stay_out():
    r = health.report(crash(COREDUMP_EXE="/home/founder/Secret film/tool (deleted)", COREDUMP_CMDLINE="tool /home/founder/script.txt",
                            MESSAGE=STACK.replace("/usr/bin/bmc-shell", "/home/founder/Secret film/tool")), "1")
    assert r["program"] == "tool"
    assert "Secret" not in json.dumps(r) and "founder" not in json.dumps(r) and "script" not in json.dumps(r)


def test_a_pretend_crash_from_an_app_is_ignored():
    assert health.report(crash(_SYSTEMD_UNIT="user@1000.service"), "1") is None
    assert health.report(failed("bmcplus-lost.service", _PID="4242"), "1") is None
    assert health.report({"MESSAGE": "Out of memory: Killed process 9 (x)", "_TRANSPORT": "stdout"}, "1") is None


def test_our_own_service_says_where_it_failed_but_not_its_words():
    lines = ["Traceback (most recent call last):", '  File "/usr/lib/bmcplus/disk", line 12, in main', "    open('/home/founder/diary')",
             '  File "/usr/lib/python3.14/pathlib/__init__.py", line 787, in read_text', "FileNotFoundError: [Errno 2] No such file: '/home/founder/diary'"]
    r = health.report(failed("bmcplus-disk.service"), "1", lambda unit: health.traceback(lines))
    assert (r["kind"], r["program"], r["what"]) == ("service", "bmcplus-disk", "FileNotFoundError")
    assert r["trace"].split("\n") == ["read_text (__init__.py:787)", "main (disk:12)"] and "diary" not in json.dumps(r)


def test_a_service_that_crashed_is_reported_once():
    assert health.report(failed("bmcplus-guard.service", "core-dump"), "1") is None
    assert health.report(failed("bmcplus-guard.service", "oom-kill"), "1") is None
    assert health.report(failed("run-p302-i171.service"), "1") is None and health.report(failed("foo.mount"), "1") is None


@pytest.mark.parametrize("line, kind, program", [
    ("Out of memory: Killed process 123 (brave) total-vm:9kB, anon-rss:1kB", "memory", "brave"),
    ("I/O error, dev mmcblk0, sector 1234 op 0x0:(READ)", "drive", "mmcblk0"),
    ("EXT4-fs error (device dm-0): ext4_lookup:1785: inode #2", "drive", "dm-0"),
    ("i915 0000:00:02.0: [drm] GPU HANG: ecode 9:1:85dffffb, in brave [812]", "system", ""),
    ("BUG: unable to handle page fault for address: ffffa", "system", ""),
    ("INFO: task kworker blocked for more than 122 seconds.", "system", "")])
def test_kernel_trouble(line, kind, program):
    r = health.report(kernel(line), "1")
    assert (r["kind"], r["program"]) == (kind, program) and not any(c.isdigit() for c in r["what"])


@pytest.mark.parametrize("line", ["usb 1-2: new high-speed USB device", "traps: brave[12] general protection fault ip:55d0 sp:7ffc", "tool[9]: segfault at 0 ip 0"])
def test_ordinary_kernel_lines_are_no_report(line):
    assert health.report(kernel(line), "1") is None


def test_the_same_crash_is_the_same_and_another_version_isn_t():
    a = health.report(crash(), "1")
    assert a["id"] == health.report(crash(at=1_900_000_000, MESSAGE=STACK.replace("+ 0x2a1b7c", "+ 0x99")), "1")["id"]
    assert len({a["id"], health.report(crash(), "2")["id"], health.report(crash(COREDUMP_SIGNAL_NAME="SIGABRT"), "1")["id"]}) == 3


# ---- the laptop's numbers

def put(root, files):
    for path, words in files.items():
        (root / path).parent.mkdir(parents=True, exist_ok=True)
        (root / path).write_text(words)


def test_the_gateway_s_numbers(tmp_path):
    b = "sys/class/power_supply/"
    put(tmp_path, {b + "BAT0/type": "Battery\n", b + "BAT0/capacity": "64", b + "BAT0/status": "Discharging", b + "BAT0/charge_full": "4100000", b + "BAT0/charge_full_design": "5000000",
                   b + "BAT0/cycle_count": "0", b + "mouse/type": "Battery", b + "mouse/scope": "Device", b + "mouse/capacity": "5",
                   "sys/class/hwmon/hwmon1/name": "coretemp", "sys/class/hwmon/hwmon1/temp1_input": "61000",
                   "proc/meminfo": "MemTotal: 3900000 kB\nMemAvailable: 900000 kB\n", "proc/pressure/memory": "some avg10=1.00 avg60=2.00 avg300=12.60 total=9\nfull avg10=0 avg60=0 avg300=0 total=0"})
    l = health.Laptop(tmp_path, tmp_path, lambda *_, **__: "active\n")
    assert l.battery() == {"percent": 64, "charging": False, "health": 82}
    assert l.heat() == {"now": 61, "top": 61}
    put(tmp_path, {"sys/class/hwmon/hwmon1/temp1_input": "50000"})
    assert l.heat() == {"now": 50, "top": 61}
    assert l.memory() == {"total": 3900000 * 1024, "free": 900000 * 1024, "waits": 13}
    assert l.safe() == {"firewall": True, "defender": True}
    l.tool = lambda *cmd, **_: "activating\n" if "bmcplus-guard.service" in cmd else "failed\n"
    assert l.safe() == {"firewall": False}


def test_a_laptop_that_tells_nothing_still_gives_the_rest(tmp_path):
    f = health.Laptop(tmp_path, tmp_path, lambda *_, **__: "").facts()
    assert "battery" not in f and "heat" not in f and f["space"]["total"] > 0


def drive_at(monkeypatch, root, name, files, tool=lambda *_, **__: ""):
    """A partition behind encryption, as on an installed laptop."""
    disk = root / f"sys/devices/pci/{name}"
    put(root, {f"sys/devices/pci/{name}/queue/x": "", f"sys/devices/pci/{name}/{name}p3/partition": "3"} | {f"sys/devices/pci/{name}/{k}": v for k, v in files.items()})
    dm = root / "sys/devices/virtual/block/dm-0"
    (dm / "slaves").mkdir(parents=True)
    (dm / "slaves" / f"{name}p3").symlink_to(disk / f"{name}p3")
    n = os.stat(root).st_dev
    (root / "sys/dev/block").mkdir(parents=True)
    (root / f"sys/dev/block/{os.major(n)}:{os.minor(n)}").symlink_to(dm)
    return health.Laptop(root, root, tool)


def test_a_built_in_card_drive_says_how_worn_it_is(tmp_path, monkeypatch):
    l = drive_at(monkeypatch, tmp_path, "mmcblk0", {"device/life_time": "0x02 0x03\n", "device/pre_eol_info": "0x01"})
    assert l.drive() == {"kind": "mmc", "used": 30}


def test_a_dying_card_drive(tmp_path, monkeypatch):
    l = drive_at(monkeypatch, tmp_path, "mmcblk0", {"device/life_time": "0x0b 0x03\n", "device/pre_eol_info": "0x03"})
    assert l.drive() == {"kind": "mmc", "used": 110, "failing": True}


def test_an_nvme_drive_through_udisks(tmp_path, monkeypatch):
    said = {"Drive": '{"type":"o","data":"/org/x"}', "SmartUpdate": "", "SmartCriticalWarning": '{"type":"as","data":[]}',
            "SmartGetAttributes": '{"type":"a{sv}","data":[{"percent_used":{"type":"y","data":7}}]}'}
    l = drive_at(monkeypatch, tmp_path, "nvme0n1", {}, lambda *cmd, **_: next(said[w] for w in cmd if w in said))
    assert l.drive() == {"kind": "nvme", "used": 7}


# ---- keeping, sending, switching

class Site:
    def __init__(self):
        self.heard, self.says = [], {"known": True}
        site = self

        class H(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                site.heard.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
                self.send_response(200 if site.says is not None else 500)
                self.end_headers()
                self.wfile.write(json.dumps(site.says).encode())

            def log_message(self, *_): pass
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
        self.url = f"http://127.0.0.1:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()


@pytest.fixture
def made(tmp_path):
    site = Site()
    (tmp_path / "me.json").write_text('{"id": "me", "key": "secret"}')
    journal = []

    def tool(*cmd, **_):
        if cmd[0] != "journalctl":
            return ""
        after = cmd[cmd.index("--after-cursor") + 1] if "--after-cursor" in cmd else ""
        at = next((i + 1 for i, e in enumerate(journal) if e["__CURSOR"] == after), 0)
        return "\n".join(json.dumps(e) for e in journal[at:])

    def make(boot="one", me=True):
        h = health.Health(tmp_path / "home", tmp_path, site.url, "0.2.0", health.Laptop(tmp_path / "none", tmp_path, tool), tool, boot, tmp_path / ("me.json" if me else "nobody"))
        h.site, h.journal = site, journal
        return h
    yield make
    site.server.shutdown()


def test_a_crash_is_sent_once_and_again_when_it_happens_again(made):
    h = made()
    h.journal.append(crash())
    h.look()
    h.look()
    assert len(h.site.heard) == 1
    q = h.site.heard[0]
    assert (q["laptop"], q["key"], q["crashes"][0]["times"]) == ("me", "secret", 1) and "space" in q["facts"]
    assert set(q["crashes"][0]) == {"id", "kind", "program", "what", "trace", "version", "times", "first", "last"}
    h.journal.append(crash(1_800_000_100))
    h.look()
    assert [c["times"] for c in h.site.heard[1]["crashes"]] == [2]


def test_offline_reports_wait(made):
    h = made()
    h.site.says = None
    h.journal.append(crash())
    h.look()
    h = made()                                     # and survive a restart of the service, without counting twice
    h.site.says = {"known": True}
    h.look()
    assert h.site.heard[-1]["crashes"][0]["times"] == 1 and len(h.reports) == 1
    assert h.answer({"do": "now"})["reports"][0]["sent"] == 1


def test_nothing_leaves_when_both_are_off(made):
    h = made()
    h.answer({"do": "switch", "what": "reports", "on": False})
    h.answer({"do": "switch", "what": "health", "on": False})
    h.journal.append(crash())
    h.look()
    assert h.site.heard == [] and len(h.reports) == 1
    h = made()
    assert h.answer({"do": "now"})["sends"] == {"reports": False, "health": False}
    h.answer({"do": "switch", "what": "reports", "on": True})
    h.answer({"do": "send"})
    h.look()
    assert h.site.heard == []                      # what happened while it was off isn't sent later


def test_only_reports_or_only_health(made):
    h = made()
    h.answer({"do": "switch", "what": "health", "on": False})
    h.journal.append(crash())
    h.look()
    assert h.site.heard[0]["facts"] is None and len(h.site.heard[0]["crashes"]) == 1


def test_a_laptop_that_never_joined_sends_nothing(made):
    h = made(me=False)
    h.journal.append(crash())
    h.look()
    assert h.site.heard == [] and h.answer({"do": "now"})["reports"]


def test_a_laptop_bmc_doesn_t_know_yet_keeps_its_reports(made):
    h = made()
    h.site.says = {"known": False}
    h.journal.append(crash())
    h.look()
    h.look()
    assert len(h.site.heard) == 1 and h.answer({"do": "now"})["reports"][0]["sent"] == 0
    h.site.says = {"known": True}
    h.answer({"do": "send"})                       # the desktop says so once it has joined
    h.look()
    assert h.answer({"do": "now"})["reports"][0]["sent"] == 1


def test_stopping_suddenly_is_noticed(made):
    made()
    h = made("two")
    assert [r["kind"] for r in h.reports] == ["stop"]


def test_a_normal_shutdown_or_a_restarted_service_isn_t(made):
    made()
    h = made()
    assert h.reports == []
    h.ended()
    assert made("two").reports == []


def test_an_empty_battery_is_no_crash(made):
    h = made()
    h.facts = {"battery": {"percent": 3, "charging": False}}
    h.running()
    assert made("two").reports == []


def test_one_problem_that_writes_many_lines_counts_once(made):
    h = made()
    for n in range(5):
        h.journal.append(kernel("I/O error, dev mmcblk0, sector 1") | {"__CURSOR": f"k{n}"})
    h.look()
    assert [r["times"] for r in h.reports] == [1]


def test_unknown_questions(made):
    h = made()
    assert h.answer({"do": "erase"}) == {"problem": "?"}
    h.answer({"do": "switch", "what": "reports", "on": "no"})
    assert h.on["reports"] is True


def test_it_keeps_the_newest_fifty(made):
    h = made()
    for n in range(60):
        h.journal.append(crash(1_800_000_000 + n, COREDUMP_EXE=f"/usr/bin/p{n}"))
    h.look()
    assert len(h.reports) == 50 and h.reports[0]["program"] == "p59"
