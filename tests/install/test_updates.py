#!/usr/bin/env python3
"""Checks how new versions are found and fetched, against a pretend GitHub.   python3 -B tests/install/test_updates.py"""
import hashlib, importlib.machinery, importlib.util, io, json, os, pathlib, tempfile, unittest, urllib.error, urllib.parse, urllib.request
from unittest import mock

PART = pathlib.Path(__file__).resolve().parents[2] / "image/parts/install/files"
loader = importlib.machinery.SourceFileLoader("disk", str(PART / "usr/lib/bmcplus/disk"))
disk = importlib.util.module_from_spec(importlib.util.spec_from_loader("disk", loader))
loader.exec_module(disk)
up = disk.updates
BODY = os.urandom(3 << 20)
SUM = hashlib.sha256(BODY).hexdigest()


def release(v, pre=False, draft=False, digest="sha256:" + SUM, name=None, size=len(BODY), i=7):
    return {"tag_name": f"os-{v}", "prerelease": pre, "draft": draft, "body": "## New\n- **Faster** `start`\n\n- <b>x</b>\x07",
            "assets": [{"id": i, "name": name or f"bmcplus-os-{v}-x86_64.img", "size": size, "digest": digest, "state": "uploaded"}]}


class Reply(io.BytesIO):
    def __init__(self, data, status=200):
        super().__init__(data if isinstance(data, bytes) else json.dumps(data).encode()); self.status = status


class GitHub:
    def __init__(self):
        self.login, self.releases, self.asked, self.poll, self.cut, self.good, self.now = "boingomediacollective", [], [], [], 0, "K1", 1000

    def __call__(self, req, timeout=None):
        u, h = req.full_url, {k.lower(): v for k, v in req.header_items()}
        form = dict(urllib.parse.parse_qsl((req.data or b"").decode()))
        self.asked.append((u, h, form))
        if u.endswith("/login/device/code"):
            return Reply({"device_code": "D" * 40, "user_code": "WDJB-MJHT", "interval": 5, "expires_in": 900})
        if u.endswith("/login/oauth/access_token"):
            if form["grant_type"] == "refresh_token":
                return Reply({"access_token": "K2", "refresh_token": "R2", "expires_in": 28800} if form["refresh_token"] == "R1" else {"error": "bad_refresh_token"})
            return Reply(self.poll.pop(0))
        if h.get("authorization") != "Bearer " + self.good:
            raise urllib.error.HTTPError(u, 401, "", {}, None)
        if u.endswith("/user"):
            return Reply({"login": self.login})
        if "/releases?" in u:
            return Reply(self.releases)
        start = int(h.get("range", "bytes=0-")[6:-1])
        part = BODY[start:]
        if self.cut:
            self.cut -= 1
            part = part[:1 << 20]
        return Reply(part, 206 if start else 200)


class Updates(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory(); self.addCleanup(t.cleanup); self.dir = pathlib.Path(t.name)
        self.g = GitHub()
        self.h = up.Hub(self.dir / "kept", {"repo": "boingomediacollective/bmcplus-os", "client_id": "Iv1"}, self.g, lambda: self.g.now)

    def signed(self, login="boingomediacollective", until=28800):
        self.g.login = login
        self.h.keep_key({"access_token": "K1", "refresh_token": "R1", "expires_in": until}, login)

    def test_sign_in_with_a_code(self):
        d = self.h.begin()
        self.assertEqual(d["code"], "WDJB-MJHT")
        self.g.poll = [{"error": "authorization_pending"}, {"error": "slow_down", "interval": 10}, {"access_token": "K1", "refresh_token": "R1", "expires_in": 28800}]
        self.assertFalse(self.h.finished(d)); self.assertFalse(self.h.finished(d)); self.assertEqual(d["every"], 10)
        self.assertTrue(self.h.finished(d)); self.assertTrue(self.h.first())
        self.assertEqual((self.h.kept / "key.json").stat().st_mode & 0o777, 0o600)
        for e in ("access_denied", "expired_token", "incorrect_device_code"):
            self.g.poll = [{"error": e}]
            with self.assertRaises(up.Trouble): self.h.finished(d)

    def test_an_old_key_is_swapped_once_and_a_dead_one_signs_out(self):
        self.signed(until=100); self.g.good = "K2"
        self.assertIsNone(self.h.newest("0.2.0"))
        self.assertEqual(self.h.read("key.json")["next"], "R2")
        self.h.keep_key({"access_token": "K1", "refresh_token": "gone", "expires_in": 1}, "x")
        with self.assertRaises(up.SignedOut): self.h.newest("0.2.0")
        self.assertEqual(self.h.login(), "")
        self.signed(); self.g.good = "other"      # taken away on GitHub
        with self.assertRaises(up.SignedOut): self.h.newest("0.2.0")
        self.assertEqual(self.h.login(), "")

    def test_the_owner_gets_new_versions_first(self):
        self.g.releases = [release("0.4.0", pre=True), release("0.3.0")]
        self.signed(); self.assertEqual(self.h.newest("0.2.0")["version"], "0.4.0")
        self.signed("friend"); self.assertEqual(self.h.newest("0.2.0")["version"], "0.3.0")

    def test_only_whole_newer_versions_count(self):
        self.signed()
        self.g.releases = [release("0.1.0"), release("0.2.0"), release("0.9.0", draft=True), release("0.8.0", digest=None), release("0.7.0", name="other.img"),
                           release("0.6.0", size=5 * 10 ** 9), release("x.1"), {"tag_name": "usb-maker-preview"}, release("0.10.0", i=9), release("0.3.0")]
        new = self.h.newest("0.2.0")
        self.assertEqual((new["version"], new["file"]), ("0.10.0", 9))        # 10 is more than 3
        self.assertEqual(new["notes"], "New\n• Faster start\n• <b>x</b>")
        self.assertEqual(self.h.known("0.10.0")[0], None)                     # after updating it isn't new any more

    def test_download_goes_on_where_it_stopped_and_is_compared(self):
        self.signed(); self.g.releases = [release("0.3.0")]; new = self.h.newest("0.2.0")
        self.g.cut = 2
        got = []
        path = self.h.fetch(new, self.dir / "d", got.append, wait=lambda s: None)
        self.assertEqual(path.read_bytes(), BODY); self.assertEqual(sum(got), len(BODY))
        self.assertIn("bytes=2097152-", [h.get("range") for _, h, _ in self.g.asked])
        path.write_bytes(b"x" * len(BODY))                                    # damaged on the drive
        with self.assertRaises(up.Trouble): self.h.fetch(new, self.dir / "d", wait=lambda s: None)
        self.assertFalse(path.exists())

    def test_no_internet_gives_up_and_keeps_what_it_has(self):
        self.signed(); self.g.releases = [release("0.3.0")]; new = self.h.newest("0.2.0")
        def down(*a, **k): raise urllib.error.URLError("down")
        self.h.open = down
        with self.assertRaisesRegex(up.Trouble, "goes on where it stopped"): self.h.fetch(new, self.dir / "d", wait=lambda s: None)

    def test_the_key_never_leaves_github(self):
        c, r = up.Careful(), urllib.request.Request("https://api.github.com/x", headers={"Authorization": "Bearer K1"})
        n = c.redirect_request(r, None, 302, "", {}, "https://release-assets.githubusercontent.com/f?sig=1")
        self.assertNotIn("authorization", [k.lower() for k, _ in n.header_items()])
        self.assertTrue(c.redirect_request(r, None, 302, "", {}, "https://api.github.com/y").has_header("Authorization"))
        for bad in ("http://release-assets.githubusercontent.com/f", "https://evil.example/f", "https://githubusercontent.com.evil.example/", "https://x@evil.example/",
                    "https://api.github.com:8443/", "https://api.github.com.evil.example/"):
            with self.assertRaises(up.Trouble): c.redirect_request(r, None, 302, "", {}, bad)

    def desk(self):
        w = disk.Work.__new__(disk.Work)
        with mock.patch.object(up, "Hub", lambda: self.h): w.__init__("desk", {"bmcplus.disk": "u", "bmcplus.slot": "a"})
        w.slot_version = lambda: "0.2.0"; w.env = lambda: {"slot": "a", "good": "a", "va": "0.2.0"}
        w.started = []; w.start = w.started.append
        return w

    def test_screens_never_see_the_key_or_choose_a_file(self):
        self.signed(); self.g.releases = [release("0.3.0")]
        w = self.desk(); self.h.newest("0.2.0")
        a = w.answer({"do": "news"})
        self.assertEqual((a["new"]["version"], a["account"], a["first"]), ("0.3.0", "boingomediacollective", True))
        self.assertNotIn("K1", json.dumps(a)); self.assertNotIn("R1", json.dumps(a)); self.assertNotIn("file", a["new"])
        self.assertIn("doesn’t save", w.answer({"do": "news_get"})["problem"])     # a fresh start has nowhere to put it
        (self.dir / "kept").touch()
        with mock.patch.object(w, "do_get") as get, mock.patch.object(disk, "RUN", self.dir):
            w.answer({"do": "news_get", "version": "9.9.9", "file": 1, "url": "https://evil.example"}); w.started[0]()
            self.assertEqual(get.call_args[0][0]["version"], "0.3.0")

    def test_installer_and_recovery_never_go_online(self):
        for mode in ("install", "recovery"):
            for name in ("news", "news_check", "news_get", "news_sign_in"):
                self.assertIn("problem", disk.Work(mode, {}).answer({"do": name}))

    def test_a_new_version_goes_next_to_the_running_one(self):
        """The whole of fill_slot, with folders in place of partitions."""
        t, b, src = (self.dir / n for n in "tbs")
        for f, d in ((src / "bmcplus/system.img", b"S" * 99), (src / "bmcplus/vmlinuz", b"V"), (src / "bmcplus/initrd.img", b"I"),
                     (t / "systems/a/system.img", b"old"), (t / "systems/b/system.img", b"older"), (b / "bmcplus/a/vmlinuz", b"old"), (b / "bmcplus/b/vmlinuz", b"older")):
            f.parent.mkdir(parents=True, exist_ok=True); f.write_bytes(d)
        disk.write_env(b, slot="a", good="a", va="0.2.0", vb="0.1.0")
        about = {"version": "0.3.0", "sha256": {n: hashlib.sha256((src / "bmcplus" / n).read_bytes()).hexdigest() for n in ("system.img", "vmlinuz", "initrd.img")}}
        w = self.desk(); w.start_files = mock.Mock(); d = mock.Mock()
        env = lambda: disk.unpack_env((b / "bmcplus/bootenv").read_text())
        with mock.patch.object(disk, "blkid", lambda p: {"UUID": "x"}):
            bad = {**about, "sha256": {**about["sha256"], "initrd.img": "0" * 64}}
            with self.assertRaises(up.Trouble): w.fill_slot(src, t, b, d, bad, "a", 0, 1)
            self.assertEqual(env(), {"slot": "a", "good": "a", "va": "0.2.0"})                     # still starts what works
            w.fill_slot(src, t, b, d, about, "a", 0, 1)
        self.assertEqual(env(), {"slot": "b", "good": "a", "va": "0.2.0", "vb": "0.3.0"})
        self.assertEqual((t / "systems/b/system.img").read_bytes(), b"S" * 99)
        self.assertEqual((t / "systems/a/system.img").read_bytes(), b"old")


if __name__ == "__main__":
    unittest.main()
