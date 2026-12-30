#!/usr/bin/env python3
"""Checks the rules of /usr/lib/bmcplus/disk without touching a real drive.   python3 -B tests/install/test_disk.py"""
import importlib.machinery, importlib.util, json, os, pathlib, subprocess, tempfile, time, unittest
from unittest import mock

HERE = pathlib.Path(__file__).resolve().parents[2]
PART = HERE / "image/parts/install/files"
loader = importlib.machinery.SourceFileLoader("disk", str(PART / "usr/lib/bmcplus/disk"))
disk = importlib.util.module_from_spec(importlib.util.spec_from_loader("disk", loader))
loader.exec_module(disk)
disk.updates.SETTINGS = PART / "usr/share/bmcplus/updates.json"
ID = {"START": "1234-ABCD", "RECOVERY": "0b6b1c0e-1111-2222-3333-444455556666", "DISK": "9b6b1c0e-1111-2222-3333-444455556666"}


class Fake(disk.Disk):
    """A drive that is a file."""
    def __init__(self, path, serial="S1"):
        self.name, self.dev, self.at, self.sys = "nvme0n1", str(path), "/sys/devices/pci/nvme0n1", pathlib.Path("/nonexistent")
        self.size, self.serial, self.model = 128 * disk.GB, serial, "Test"

    def parts(self): return []


class Rules(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory(); self.addCleanup(self.t.cleanup)
        self.dir = pathlib.Path(self.t.name)
        (self.dir / "d").write_bytes(os.urandom(2 * disk.MIB))
        self.d = Fake(self.dir / "d")
        self.w = disk.Work("install", {"bmcplus.install": "", "bmcplus.id": "AAAA-BBBB"})
        self.w.disks = lambda: [self.d]
        self.started = []
        self.w.start = lambda job: self.started.append(job)
        self.enterContext(mock.patch.object(disk, "checks", lambda d: []))

    def deal(self):
        a = self.w.answer({"do": "agree", "disk": self.d.print_(), "copied": True})
        self.assertIn("ticket", a)
        return a["ticket"]

    def stick(self, saved="none", size=32 * disk.GB):
        w = disk.Work("stick", {"bmcplus.id": "AAAA-BBBB"})
        d = Fake(self.dir / "d"); d.size = size; w.own = lambda: d; w.saved = lambda d: saved; w.started = []; w.start = w.started.append
        return w

    def test_running_from_usb_never_reaches_a_built_in_drive(self):
        self.assertEqual(disk.mode_from(disk.start_words("boot=bmcplus bmcplus.id=1-2 quiet")), "stick")
        w = self.stick()
        for name in ("agree", "install", "update", "repair", "recovery", "checks"):
            self.assertIn("problem", w.answer({"do": name}))
        sys = self.dir / "sys"; (sys / "block").mkdir(parents=True)
        for n, at in (("sda", "pci/ata1/sda"), ("sdb", "pci/usb1/1-1/sdb")):
            for part in ("", f"/{n}1"):
                (sys / "devices" / (at + part)).mkdir(parents=True, exist_ok=True)
            (sys / "devices" / at / f"{n}1/partition").write_text("1"); (sys / "devices" / at / "size").write_text("1000")
            (sys / "block" / n).symlink_to(sys / "devices" / at)
        with mock.patch.object(disk, "blkid", lambda p: {"UUID": "AAAA-BBBB"}):
            self.assertEqual(disk.usb_disk("aaaa-bbbb", sys).name, "sdb")          # both claim the id; only the USB counts
        with mock.patch.object(disk, "blkid", lambda p: {}), self.assertRaises(disk.Problem):
            disk.usb_disk("AAAA-BBBB", sys)

    def test_saving_on_the_usb(self):
        ok = {"do": "save_here", "password": "Tall-tree-42"}
        for w, q in ((self.stick("open"), ok), (self.stick("other"), {**ok, "word": "ERASE"}), (self.stick(size=8 * disk.GB), ok),
                     (self.stick(), {**ok, "password": "short"}), (self.stick(), {"do": "save_here"}),
                     (self.stick("closed"), ok), (self.stick("closed"), {**ok, "word": "erase"})):
            self.assertIn("problem", w.answer(q)); self.assertEqual(w.started, [])
        for w, q in ((self.stick(), ok), (self.stick("closed"), {**ok, "word": "ERASE"})):
            self.assertEqual(w.answer(q), {}); self.assertEqual(len(w.started), 1)

    def test_starting_over_keeps_the_part_bmcos_may_be_running_from(self):
        for parts, touched in (([1], True), ([1, 2], True), ([1, 2, 3], False)):
            w, calls = self.stick("closed" if len(parts) > 2 else "none"), []
            d = w.own(); d.parts = lambda: parts; d.part = lambda n: f"part{n}"; w.wipe = lambda p: calls.append(["wipe", p])
            stop = RuntimeError()

            def run(*c, **k):
                calls.append(list(map(str, c)))
                if c[1] == "luksFormat":
                    raise stop
            with mock.patch.object(disk, "run", run), self.assertRaises(RuntimeError):
                w.do_save_here(d, "Tall-tree-42")
            self.assertEqual(any("part2" in c or c[0] == "sfdisk" for c in calls), touched)
            self.assertEqual(["wipe", "part3"] in calls, not touched)

    def test_a_version_that_failed_is_not_offered_as_new(self):
        for words, want in (({"bmcplus.slot": "a", "bmcplus.fellback": ""}, "0.3.0"), ({"bmcplus.slot": "a"}, None)):
            w = self.stick(); w.words.update(words); w.env = lambda: {"va": "0.2.0", "vb": "0.3.0"}; w.hub = disk.updates.Hub(self.dir / (want or "none"), {"repo": "a/b", "client_id": "x"})
            w.note_failed(); self.assertEqual(w.hub.read("failed.json").get("version"), want)

    def test_what_is_on_the_usb(self):
        w = self.stick(); del w.saved; self.enterContext(mock.patch.object(disk, "RUN", self.dir)); d = mock.Mock(); d.part = lambda n: n
        for parts, ids, want in (([1], {}, "none"), ([1, 2, 3], {2: {"LABEL": "bmcOS-new"}, 3: {"TYPE": "crypto_LUKS", "LABEL": "bmcOS-usb"}}, "closed"),
                                 ([1, 2, 3], {2: {"LABEL": "bmcOS-new"}}, "none"), ([1, 2, 3], {2: {"LABEL": "bmcOS-new"}, 3: {"TYPE": "ntfs"}}, "other"),
                                 ([1, 2], {2: {"TYPE": "exfat", "LABEL": "Shoot"}}, "other"), ([1, 2, 3], {3: {"TYPE": "crypto_LUKS", "LABEL": "mine"}}, "other")):
            d.parts = lambda: parts
            with mock.patch.object(disk, "blkid", lambda p: ids.get(p, {})):
                self.assertEqual(w.saved(d), want)
        (self.dir / "kept").touch(); self.assertEqual(w.saved(d), "open")

    def test_going_back_on_a_usb_ends_at_what_the_usb_maker_wrote(self):
        w = self.stick(); w.about = lambda f: {"version": "0.2.0"}
        self.assertEqual(w.before({"slot": "a", "va": "0.3.0"}), ("a", "0.3.0"))
        w.words["bmcplus.slot"] = "a"; self.assertEqual(w.before({"slot": "a", "va": "0.3.0"}), ("", "0.2.0"))
        self.assertEqual(w.before({"slot": "a", "va": "0.4.0", "vb": "0.3.0"}), ("b", "0.3.0"))

    def test_every_start_menu_line_has_its_picture(self):
        import re
        have = set(re.findall(r'"(\w+)": "[A-Z]', re.search(r"START_LINES = \{(.*?)\n\}", (HERE / "branding/build.py").read_text(), re.S)[1]))
        for f in (HERE / "image/grub.cfg", PART / "usr/share/bmcplus/boot/menu.cfg"):
            lines = re.findall(r'^\s*menuentry (.*)', f.read_text(), re.M)
            self.assertTrue(lines)
            for l in lines:
                self.assertIn(re.search(r"--class (\w+)", l)[1], have)

    def test_an_unknown_start_can_do_nothing(self):
        self.assertEqual(disk.mode_from(disk.start_words("boot=other quiet")), "")
        w = disk.Work("", {})
        for name in ("look", "agree", "install", "update", "repair", "password", "back"):
            self.assertIn("problem", w.answer({"do": name}))

    def test_each_start_has_only_its_own_powers(self):
        self.assertEqual(disk.mode_from(disk.start_words("bmcplus.id=1 bmcplus.install")), "install")
        self.assertEqual(disk.mode_from(disk.start_words("bmcplus.id=1 bmcplus.recovery")), "recovery")
        self.assertEqual(disk.mode_from(disk.start_words("bmcplus.disk=1 bmcplus.slot=a")), "desk")
        for name in ("install", "agree", "update", "repair", "start", "do_install", "__init__", "wipe", None, 3):
            self.assertIn("problem", disk.Work("desk", {}).answer({"do": name}))
        self.assertIn("problem", self.w.answer([]))

    def test_erasing_needs_two_yeses(self):
        ok = {"do": "install", "word": "ERASE", "password": "Tall-tree-42"}
        self.assertIn("problem", self.w.answer(ok))                                  # no first yes
        self.assertIn("problem", self.w.answer({"do": "agree", "disk": self.d.print_()}))   # box not ticked
        self.assertIn("problem", self.w.answer({**ok, "ticket": "0" * 32}))
        t = self.deal()
        self.assertIn("problem", self.w.answer({**ok, "ticket": t, "word": "erase"}))
        self.assertIn("problem", self.w.answer({**ok, "ticket": t, "password": "short"}))
        self.assertEqual(self.started, [])
        self.assertEqual(self.w.answer({**ok, "ticket": t}), {})                     # both typos could be corrected
        self.assertEqual(len(self.started), 1)
        self.assertIn("problem", self.w.answer({**ok, "ticket": t}))                 # a ticket works once
        self.assertEqual(len(self.started), 1)

    def test_an_old_yes_runs_out(self):
        t = self.deal(); self.w.deal["until"] = time.monotonic() - 1
        self.assertIn("problem", self.w.answer({"do": "install", "ticket": t, "word": "ERASE", "password": "Tall-tree-42"}))
        self.assertEqual(self.started, [])

    def test_the_drive_must_be_the_one_that_was_shown(self):
        for change in (lambda: (self.dir / "d").write_bytes(b"other" * disk.MIB), lambda: setattr(self.d, "serial", "S2"),
                       lambda: setattr(self.d, "size", 1), lambda: setattr(self.d, "at", "/sys/elsewhere")):
            t = self.deal(); change()
            self.assertIn("changed", self.w.answer({"do": "install", "ticket": t, "word": "ERASE", "password": "Tall-tree-42"})["problem"])
        self.assertEqual(self.started, [])

    def test_a_failed_check_stops_the_first_yes(self):
        with mock.patch.object(disk, "checks", lambda d: [{"name": "Power", "state": "stop", "text": "Plug in"}]):
            self.assertEqual(self.w.answer({"do": "agree", "disk": self.d.print_(), "copied": True}), {"problem": "Plug in"})

    def test_a_damaged_usb_is_found_before_erasing(self):
        self.w.source = self.dir; f = self.dir / "bmcplus"; f.mkdir()
        for n in ("system.img", "vmlinuz", "initrd.img"): (f / n).write_bytes(n.encode() * 99)
        sums = {n: disk.sha(f / n) for n in ("system.img", "vmlinuz", "initrd.img")}
        (f / "about.json").write_text(json.dumps({"version": "1.0.0", "sha256": sums}))
        self.assertEqual(self.w.check_source(10)["version"], "1.0.0")
        (f / "system.img").write_bytes(b"x")
        before = self.d.print_()
        with mock.patch.object(disk, "run", side_effect=AssertionError("touched the drive")):
            with self.assertRaises(disk.Problem): self.w.do_install(self.d, before, "Tall-tree-42")
        self.assertFalse(self.w.job.get("erased")); self.assertEqual(self.d.print_(), before)

    def test_only_built_in_drives(self):
        root = self.dir / "sys"
        def add(name, where, **f):
            real = root / "devices" / where / name; (real / "device").mkdir(parents=True)
            (real / "size").write_text("250000000")
            for k, v in f.items(): (real / k.replace("__", "/")).write_text(v)
            (root / "block").mkdir(exist_ok=True); (root / "block" / name).symlink_to(real)
        add("mmcblk0", "pci/mmc0", device__type="MMC"); add("mmcblk0boot0", "pci/mmc0"); add("mmcblk1", "pci/mmc1", device__type="SD")
        add("sda", "pci/xhci/usb2/2-1"); add("sdb", "pci/ata1", removable="1"); add("nvme0n1", "pci/nvme"); add("loop0", "virtual"); add("zram0", "virtual"); add("dm-0", "virtual")
        self.assertEqual([d.name for d in disk.inner_disks(root)], ["mmcblk0", "nvme0n1"])

    def test_power(self):
        def p(**k):
            t = pathlib.Path(tempfile.mkdtemp(dir=self.dir))
            for n, f in k.items():
                (t / n).mkdir()
                for a, v in f.items(): (t / n / a).write_text(v)
            return disk.power_state(t)
        bat = dict(type="Battery", capacity="80", status="Discharging")
        self.assertEqual(p(B=bat, A=dict(type="Mains", online="0")), (False, 80))
        self.assertEqual(p(B=bat, A=dict(type="Mains", online="1")), (True, 80))
        self.assertEqual(p(B=bat, C=dict(type="USB", online="1"), D=dict(type="USB", online="0")), (True, 80))
        self.assertEqual(p(), (None, None))

    def test_windows_sticks(self):
        self.assertEqual(disk.windows_kind(["bootmgr.efi", "sources/boot.wim", "sources/install.swm"]), "full")
        self.assertEqual(disk.windows_kind(["bootmgr", "Sources/Boot.wim", "sources/Reconstruct.WIM"]), "full")
        self.assertEqual(disk.windows_kind(["bootmgr.efi", "sources/boot.wim"]), "repair")
        self.assertEqual(disk.windows_kind(["holiday.jpg", "sources/boot.wim"]), "")

    def test_passwords(self):
        for bad in ("", "short", "12345678901", "aaaaaaaa", "Password1", "pässwörter", "x" * 129): self.assertTrue(disk.password_problem(bad), bad)
        for good in ("Tall-tree-42", "correct horse"): self.assertFalse(disk.password_problem(good), good)

    def test_the_startup_script_reads_codes_the_same_way(self):
        code = disk.new_code(); self.assertRegex(code, r"^([0-9A-Z]{5}-){4}[0-9A-Z]{5}$")
        script = (HERE / "image/files/usr/share/initramfs-tools/scripts/bmcplus").read_text()
        fn = script[script.index("plain_code() {"):]; fn = fn[:fn.index("\n}\n") + 3]
        for typed in (code, code.lower(), code.replace("-", " "), code.replace("0", "o").replace("1", "l")):
            self.assertEqual(disk.plain_code(typed), code.replace("-", ""))
            self.assertEqual(subprocess.run(["sh", "-c", fn + 'plain_code "$1"', "x", typed], capture_output=True, text=True).stdout, code.replace("-", ""))
        self.assertEqual(disk.plain_code("my password"), "")

    def test_wrong_passwords_slow_down(self):
        w = disk.Work("desk", {})
        with mock.patch.object(disk, "run", return_value=subprocess.CompletedProcess([], 2, "", "")):
            for _ in range(5):
                with self.assertRaisesRegex(disk.Problem, "isn’t right"): w.test("/dev/x", w.secret({"password": "no"}))
            self.assertIn("Too many", w.answer({"do": "password", "password": "no", "new": "Tall-tree-42"})["problem"])

    def test_start_file(self):
        e = {"slot": "b", "good": "a", "vb": "0.2.0", "tries": ""}
        self.assertEqual(len(disk.pack_env(e)), 1024)
        self.assertEqual(disk.unpack_env(disk.pack_env(e)), {"slot": "b", "good": "a", "vb": "0.2.0"})

    def test_start_menus_fill_in(self):
        for n in ("grub.cfg", "start.cfg", "menu.cfg"):
            t = disk.fill((PART / "usr/share/bmcplus/boot" / n).read_text(), **ID)
            self.assertNotRegex(t, "@[A-Z]+@")
        with self.assertRaises(ValueError): disk.fill("@DISK@", DISK="a; reboot")

    def test_secrets_never_reach_a_command_line(self):
        r = disk.run("sh", "-c", 'cat {0}; echo; cat {1}; tr "\\0" " " < /proc/$$/cmdline', secrets_=("one ?", "two"))
        self.assertTrue(r.stdout.startswith("one ?\ntwo")); self.assertNotIn("one", r.stdout[9:])


class Guard(unittest.TestCase):
    """may-write: no, unless this is an installed laptop or the one drive the installer opened."""
    def test_it(self):
        with tempfile.TemporaryDirectory() as t:
            s = pathlib.Path(t, "m"); s.write_text((PART / "usr/lib/bmcplus/may-write").read_text().replace("/run/bmcplus", t))
            ask = lambda p: subprocess.run(["sh", s, p]).returncode == 0
            self.assertFalse(ask("/devices/a/nvme0n1"))
            w = pathlib.Path(t, "writable"); w.write_text("\n"); self.assertFalse(ask("/devices/a/nvme0n1"))
            w.write_text("/devices/a/nvme0n1\n")
            self.assertTrue(ask("/devices/a/nvme0n1")); self.assertTrue(ask("/devices/a/nvme0n1/nvme0n1p2"))
            self.assertFalse(ask("/devices/a/nvme0n10")); self.assertFalse(ask("/devices/b/sda"))
            w.unlink(); pathlib.Path(t, "installed").touch(); self.assertTrue(ask("/devices/b/sda"))


if __name__ == "__main__":
    unittest.main()
