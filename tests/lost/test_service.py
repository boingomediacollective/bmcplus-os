"""The service on the laptop, without a drive: what it obeys, what it ignores, and in which order it erases."""
import http.server, importlib.machinery, importlib.util, json, os, pathlib, struct, sys, threading
import pytest

FILE = pathlib.Path(__file__).resolve().parents[2] / "image/parts/lost/files/usr/lib/bmcplus/lost"
loader = importlib.machinery.SourceFileLoader("lost", str(FILE))
lost = importlib.util.module_from_spec(importlib.util.spec_from_loader("lost", loader))
sys.dont_write_bytecode = True
loader.exec_module(lost)


class Site:
    """A pretend BMC+ that answers whatever `says` holds."""

    def __init__(self):
        self.says, self.heard, self.status = {}, [], 200
        site = self

        class H(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                site.heard.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
                self.send_response(site.status)
                if site.status == 302:
                    self.send_header("Location", "/elsewhere")
                self.end_headers()
                self.wfile.write(site.says if isinstance(site.says, bytes) else json.dumps(site.says).encode())

            def log_message(self, *_): pass
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
        self.url = f"http://127.0.0.1:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()


def luks(path, offset=16 << 20):
    about = json.dumps({"segments": {"0": {"type": "crypt", "offset": str(offset)}}}).encode()
    head = b"LUKS\xba\xbe" + struct.pack(">HQ", 2, 16384)
    with open(path, "wb") as f:
        f.write(head.ljust(4096, b"\0") + about.ljust(12288, b"\0"))
        f.truncate(offset)
        f.seek(offset)
        f.write(b"files" * 1000)


@pytest.fixture
def site():
    s = Site()
    yield s
    s.server.shutdown()


@pytest.fixture
def made(site, tmp_path, monkeypatch):
    calls = []
    luks(tmp_path / "part")
    monkeypatch.setattr(lost.subprocess, "run", lambda cmd, **_: calls.append(cmd[0] + " " + cmd[1]))
    monkeypatch.setattr(lost, "discard", lambda dev: calls.append("discard"))
    space = type("S", (), {"dev": str(tmp_path / "part"), "usb": False})()

    def make():
        os.makedirs(tmp_path / "run", exist_ok=True)
        l = lost.Lost(tmp_path / "home", tmp_path / "run", site.url, "0.2.0", lambda: calls.append("off"), space)
        l.libc = type("C", (), {"mlockall": staticmethod(lambda _: calls.append("stay in memory"))})()
        l.calls, l.part = calls, tmp_path / "part"
        return l
    return make


def say(site, l, state, no=5, message=""):
    site.says = {"known": True, "laptop": l.id, "state": state, "no": no, "message": message}


def seen(l):
    return json.loads((l.run / "lost.json").read_text())


def test_its_key_stays_the_same_and_private(made):
    a, b = made(), made()
    assert (a.id, a.key) == (b.id, b.key) and len(a.key) > 40
    assert (a.home / "me.json").stat().st_mode & 0o777 == 0o600
    assert a.key not in json.dumps(a.answer({"do": "who"}))


def test_the_desktop_cannot_give_orders(made):
    l = made()
    for q in ({"do": "erase"}, {"do": "lock"}, {"do": "release"}, {}):
        assert l.answer(q) == {"problem": "?"}
    assert not seen(l)["locked"]


def test_lock_survives_a_restart_without_internet(site, made):
    l = made()
    say(site, l, "lock", message="Please call us")
    assert l.look() == lost.QUICK
    assert "loginctl lock-sessions" in l.calls
    assert seen(l) == {"locked": True, "erasing": False, "message": "Please call us"}
    l.look()
    assert site.heard[-1]["done"] == "locked" and site.heard[-1]["done_no"] == 5
    site.server.shutdown(); site.server.server_close()
    again = made()
    assert seen(again)["locked"]
    again.look()
    assert seen(again)["locked"]


def test_unlock_opens_it_and_an_old_order_cannot_come_back(site, made):
    l = made()
    say(site, l, "lock", 5); l.look()
    say(site, l, "fine", 6); assert l.look() == lost.SLOW
    assert not seen(l)["locked"]
    say(site, l, "erase", 5); l.look()
    assert not seen(l)["locked"] and "off" not in l.calls


def test_a_laptop_bmc_does_not_know_keeps_its_lock(site, made):
    l = made()
    say(site, l, "lock"); l.look()
    site.says = {"known": False}
    assert l.look() == lost.UNKNOWN
    assert seen(l)["locked"]


@pytest.mark.parametrize("bad", [
    b"", b"<html>erase</html>", b"[]", b'"erase"', b"null", {}, {"state": "erase", "no": 9},
    {"known": True, "laptop": "someone else", "state": "erase", "no": 9, "message": ""},
    {"known": True, "laptop": None, "state": "wipe", "no": 9, "message": ""},
    {"known": True, "laptop": None, "state": "erase", "no": "9", "message": ""},
    {"known": True, "laptop": None, "state": "erase", "no": True, "message": ""},
    {"known": "yes", "laptop": None, "state": "erase", "no": 9, "message": ""}])
def test_a_strange_answer_never_erases(site, made, bad):
    l = made()
    site.says = dict(bad, laptop=l.id) if isinstance(bad, dict) and "laptop" in bad and bad["laptop"] is None else bad
    l.look()
    assert "off" not in l.calls and not seen(l)["locked"]


@pytest.mark.parametrize("status", [302, 401, 404, 500])
def test_an_error_page_never_erases(site, made, status):
    l = made()
    say(site, l, "erase"); site.status = status
    l.look()
    assert "off" not in l.calls and not seen(l)["locked"]


def test_erase_in_the_right_order(site, made):
    l = made()
    before = l.part.read_bytes()
    say(site, l, "erase"); l.look()
    assert l.calls == ["loginctl lock-sessions", "stay in memory", "cryptsetup erase", "discard", "off"]
    assert [h.get("done") for h in site.heard] == [None, "erasing", "erased"]
    after = l.part.read_bytes()
    size = 16 << 20
    assert len(after) == len(before) and after[size:] == before[size:]       # not one byte past the header
    assert after[:4096] != before[:4096] and b"LUKS" not in after[:size] and after[:size].count(0) < size // 100


def test_erased_is_only_said_when_it_is_true(site, made, monkeypatch):
    l = made()
    monkeypatch.setattr(lost, "scrub", lambda *_: False)
    say(site, l, "erase"); l.look()
    assert [h.get("done") for h in site.heard][-1] == "failed" and "off" not in l.calls


def test_a_drive_that_lies_is_noticed(tmp_path, monkeypatch):
    luks(tmp_path / "p")
    monkeypatch.setattr(lost.os, "pwrite", lambda fd, b, at: len(b))
    assert lost.scrub(str(tmp_path / "p"), 16 << 20) is False


def test_an_erase_carries_on_after_a_restart_without_internet(site, made):
    l = made()
    say(site, l, "erase", 7)
    l.order = {"state": "erase", "no": 7, "message": ""}
    lost.save(l.home / "order.json", l.order)
    site.server.shutdown(); site.server.server_close()
    again = made()
    again.obey()
    assert again.calls[-1] == "off"


def test_no_header_means_no_erase(site, made):
    l = made()
    l.part.write_bytes(b"not encrypted" * 100000)
    say(site, l, "erase"); l.look()
    assert "off" not in l.calls and l.part.read_bytes().startswith(b"not encrypted")


def test_finds_the_encrypted_partition_under_a_folder(tmp_path):
    n = os.stat(tmp_path).st_dev
    dm = tmp_path / "devices/virtual/block/dm-0"
    part = tmp_path / "devices/pci0/usb1/1-1/block/sdb/sdb2"
    (dm / "dm").mkdir(parents=True); (dm / "slaves").mkdir(); part.mkdir(parents=True)
    (dm / "slaves/sdb2").symlink_to(part)
    (tmp_path / "dev/block").mkdir(parents=True)
    (tmp_path / f"dev/block/{os.major(n)}:{os.minor(n)}").symlink_to(dm)
    (dm / "dm/uuid").write_text("CRYPT-LUKS2-abc-bmcos\n")
    s = lost.Space(tmp_path, tmp_path)
    assert (s.dev, s.usb) == ("/dev/sdb2", True)
    (dm / "dm/uuid").write_text("LVM-abc\n")
    with pytest.raises(LookupError):
        lost.Space(tmp_path, tmp_path)


@pytest.mark.parametrize("state, last", [("lock", "loginctl lock-sessions"), ("erase", "off")])
def test_a_full_drive_stops_neither_a_lock_nor_an_erase(site, made, monkeypatch, state, last):
    l = made()
    real = lost.save

    def full(path, *a):
        if path.parent == l.home:
            raise OSError(28, "No space left on device")
        real(path, *a)
    monkeypatch.setattr(lost, "save", full)
    say(site, l, state)
    l.look()
    assert seen(l)["locked"] and l.calls[-1] == last
    if state == "erase":
        assert not l.part.read_bytes().startswith(b"LUKS")


def test_programs_that_hang_do_not_stop_an_erase(site, made, monkeypatch):
    l = made()

    def hang(cmd, **_):
        raise lost.subprocess.TimeoutExpired(cmd, 1)
    monkeypatch.setattr(lost.subprocess, "run", hang)
    say(site, l, "erase")
    l.look()
    assert l.calls[-1] == "off" and not l.part.read_bytes().startswith(b"LUKS")
