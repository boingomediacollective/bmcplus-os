"""What people do with ~/Shared, end to end. Run: python3 -m pytest drive/tests -x -q (needs FUSE)."""
import errno, hashlib, json, os, shutil, subprocess, sys, time
import pytest
sys.path.insert(0, os.path.dirname(__file__))
from rig import Rig, wait


@pytest.fixture(scope="module")
def world():
    with Rig() as r:
        yield r, r.laptop("gateway", "Malakai", "h.malakai.s"), r.laptop("sams", "Sam", "h.sam.s")

@pytest.fixture
def all(world, request):
    r, m, s = world
    d = request.node.name
    (m.shared / d).mkdir()
    wait(lambda: (s.shared / d).is_dir())
    m.said.clear(); s.said.clear()
    return r, m, s, m.shared / d, s.shared / d, r.files / d


def test_everyday(all):
    r, m, s, a, b, pc = all
    (a / "notes.txt").write_text("hello")
    assert (pc / "notes.txt").read_text() == "hello"
    assert (a / "notes.txt").stat().st_size == 5
    wait(lambda: (b / "notes.txt").exists()); assert (b / "notes.txt").read_text() == "hello"
    with open(a / "notes.txt", "a") as f: f.write(" again")
    assert (a / "notes.txt").read_text() == "hello again"
    wait(lambda: (b / "notes.txt").read_text() == "hello again")
    (a / "Sub/Deep").mkdir(parents=True); os.rename(a / "notes.txt", a / "Sub/Deep/n.txt")
    assert sorted(os.listdir(a)) == ["Sub"]
    assert (pc / "Sub/Deep/n.txt").read_text() == "hello again"
    os.rename(a / "Sub", a / "Moved"); assert (a / "Moved/Deep/n.txt").read_text() == "hello again"
    (a / "empty").touch(); assert (pc / "empty").stat().st_size == 0
    os.truncate(a / "Moved/Deep/n.txt", 5); assert (pc / "Moved/Deep/n.txt").read_text() == "hello"
    os.utime(a / "Moved/Deep/n.txt", (1e9, 1e9)); assert int((a / "Moved/Deep/n.txt").stat().st_mtime) == 10**9
    assert os.statvfs(a).f_blocks >= 0
    with pytest.raises(OSError): os.symlink("/etc", a / "l")
    with pytest.raises(OSError): os.link(a / "empty", a / "h")
    for bad in ["a:b", "CON", "x?", "tail."]:
        with pytest.raises(OSError) as e: (a / bad).write_text("x")
        assert e.value.errno == errno.EINVAL, bad

def test_big_files(all):
    r, m, s, a, b, pc = all
    src = r.dir / "big.bin"; src.write_bytes(os.urandom(1 << 20) * 60 + b"end")
    want = hashlib.sha256(src.read_bytes()).hexdigest()
    t = time.time(); shutil.copyfile(src, a / "big.mov"); up = time.time() - t
    assert hashlib.sha256((pc / "big.mov").read_bytes()).hexdigest() == want
    wait(lambda: (b / "big.mov").exists())
    t = time.time(); got = hashlib.sha256((b / "big.mov").read_bytes()).hexdigest(); down = time.time() - t
    assert got == want
    print(f"up {60/up:.0f} MB/s, down {60/down:.0f} MB/s")
    with open(b / "big.mov", "rb") as f, open(src, "rb") as g:
        for at in [50 << 20, 3, 59 << 20, (60 << 20) - 1, 12345678]:
            f.seek(at); g.seek(at); assert f.read(300000) == g.read(300000)
    # Changing the middle keeps the rest.
    with open(a / "big.mov", "r+b") as f: f.seek(30 << 20); f.write(b"CHANGED"); f.seek(0); assert len(f.read(10)) == 10
    d = (pc / "big.mov").read_bytes()
    assert d[30 << 20:][:7] == b"CHANGED" and len(d) == (60 << 20) + 3 and d.endswith(b"end")

def test_two_people_one_file(all):
    r, m, s, a, b, pc = all
    (a / "Script.txt").write_text("one"); wait(lambda: (b / "Script.txt").exists())
    fa, fb = open(a / "Script.txt", "r+"), open(b / "Script.txt", "r+")
    fa.read(), fb.read()
    fa.write(" by M"); fb.write(" by S"); fa.close(); fb.close()
    wait(lambda: len(os.listdir(pc)) == 2)
    assert (pc / "Script.txt").read_text() == "one by M"
    assert (pc / "Script (Sam’s version).txt").read_text() == "one by S"
    for l in (m, s): wait(lambda: any(x["say"] == "clash" and x["by"] == "Sam" for x in l.said))

def test_saving_by_swapping(all):
    r, m, s, a, b, pc = all   # how most editors save
    f = "doc.txt"; (a / f).write_text("v1"); wait(lambda: (b / f).exists())
    assert (a / f).read_text() == "v1" == (b / f).read_text()
    def swap(d, text): (d / ".t").write_text(text); os.replace(d / ".t", d / f)
    swap(a, "v2 by M"); assert (pc / f).read_text() == "v2 by M" and os.listdir(pc) == [f]
    swap(b, "v2 by S")
    assert (pc / f).read_text() == "v2 by M" and (pc / "doc (Sam’s version).txt").read_text() == "v2 by S"
    # Renamed before it is closed.
    h = open(a / "x.part", "w"); h.write("whole"); h.flush(); os.rename(a / "x.part", a / "x.mov"); h.close()
    assert (pc / "x.mov").read_text() == "whole" and not (a / "x.part").exists()

def test_seen_while_written(all):
    r, m, s, a, b, pc = all
    f = open(a / "render.mov", "wb"); f.write(b"x" * 3_000_000); f.flush()
    assert (a / "render.mov").stat().st_size == 3_000_000 and "render.mov" in os.listdir(a)
    assert (a / "render.mov").read_bytes() == b"x" * 3_000_000
    assert not (b / "render.mov").exists() and os.listdir(pc) == []
    f.write(b"y"); f.close()
    assert (pc / "render.mov").stat().st_size == 3_000_001
    g = open(a / "gone", "w"); g.write("x"); os.unlink(a / "gone"); g.close()
    with open(a / "tmp", "w+") as h: os.unlink(a / "tmp"); h.write("still mine"); h.seek(0); assert h.read() == "still mine"
    assert not (pc / "gone").exists() and not (a / "gone").exists()

def test_trash(all):
    r, m, s, a, b, pc = all
    (a / "F").mkdir(); (a / "F/x.txt").write_text("keep me"); (a / "F/y.txt").write_text("me too")
    n = len(m.ask(do="trash")["ok"])
    rel = f"{a.name}/F"
    assert m.ask(do="delete", path=rel)["ok"] is True and not (a / "F").exists()
    t = s.ask(do="trash")["ok"]
    assert len(t) == n + 1 and (t[0]["path"], t[0]["by"], t[0]["folder"]) == (rel, "Malakai", True)
    assert s.ask(do="back", item=t[0]["id"])["ok"] == rel
    wait(lambda: (a / "F/x.txt").exists()); assert (a / "F/x.txt").read_text() == "keep me"
    os.unlink(a / "F/x.txt"); assert m.ask(do="trash")["ok"][0]["path"] == rel + "/x.txt"
    for bad in ["", "..", "../System", "/etc"]: assert "no" in m.ask(do="delete", path=bad)
    with pytest.raises(OSError) as e: os.rmdir(a / "F")
    assert e.value.errno == errno.ENOTEMPTY

def test_real_programs(all):
    r, m, s, a, b, pc = all
    subprocess.run(["git", "init", "-q", a / "repo"], check=True)
    subprocess.run("echo hi > f && git add f && git -c user.name=x -c user.email=x@x commit -qm x && git fsck --full", shell=True, check=True, cwd=a / "repo")
    subprocess.run(["cp", "-a", a / "repo", a / "copy"], check=True)
    subprocess.run(["diff", "-r", a / "repo", a / "copy"], check=True)
    subprocess.run(["tar", "cf", a / "t.tar", "-C", a, "repo"], check=True); subprocess.run(["tar", "df", a / "t.tar", "-C", a], check=True)
    import sqlite3
    c = sqlite3.connect(a / "db.sqlite"); c.execute("create table t(x)"); c.executemany("insert into t values(?)", [(i,) for i in range(500)]); c.commit()
    assert c.execute("select sum(x) from t").fetchone()[0] == 124750; c.close()
    assert sqlite3.connect(pc / "db.sqlite").execute("select count(*) from t").fetchone()[0] == 500
    shutil.rmtree(a / "copy"); assert not (pc / "copy").exists()

def test_nothing_else_is_reachable(all):
    r, m, s, a, b, pc = all
    (r.dir / "E/private.txt").write_text("private")
    os.symlink(r.dir / "E", pc / "out"); os.symlink(r.dir / "E/private.txt", pc / "p.txt"); (pc / "ok.txt").write_text("x")
    wait(lambda: (a / "ok.txt").exists())
    assert os.listdir(a) == ["ok.txt"]
    for p in ["out", "out/private.txt", "p.txt"]:
        assert not (a / p).exists()
        with pytest.raises(OSError): (a / p).write_text("x")
    assert (r.dir / "E/private.txt").read_text() == "private"

def test_kept_when_off(all):
    r, m, s, a, b, pc = all
    (a / "P").mkdir(); (a / "P/cut.txt").write_text("v1"); (a / "P/other.txt").write_text("o"); (a / "big.txt").write_text("not kept")
    rel = f"{a.name}/P"
    m.ask(do="keep", path=rel, on=True)
    done = lambda: next((k for k in m.status["kept"] if k["path"] == rel and k["state"] == "" and k["done"] == k["total"] > 0), None)
    wait(done)
    (b / "P/cut.txt").write_text("v2 longer"); wait(lambda: (done() or {}).get("total") == 10, 20)
    r.stop_pc(); m.wait_state("off")
    t = time.time()
    assert (a / "P/cut.txt").read_text() == "v2 longer" and sorted(os.listdir(a / "P")) == ["cut.txt", "other.txt"]
    with pytest.raises(OSError) as e: (a / "P/cut.txt").write_text("x")
    assert e.value.errno == errno.EROFS
    with pytest.raises(OSError): (a / "big.txt").read_text()
    os.listdir(m.shared); os.statvfs(m.shared)
    assert time.time() - t < 6, "being off must never hold programs up"
    r.start_pc(); m.wait_state("on", 40); s.wait_state("on", 40)
    assert (a / "big.txt").read_text() == "not kept"
    m.ask(do="keep", path=rel, on=False); wait(lambda: not m.status["kept"])
    wait(lambda: not list((m.home / "data/bmc/drive/kept/files").iterdir()), 20)

def test_short_drop_while_copying(all):
    r, m, s, a, b, pc = all
    data = os.urandom(1 << 20) * 8
    with open(b / "r.bin", "wb") as f: f.write(data)
    wait(lambda: (a / "r.bin").exists())
    with open(a / "r.bin", "rb") as f:
        first = f.read(1 << 20); r.stop_pc(); r.start_pc()
        assert first + f.read() == data
    m.wait_state("on", 40); s.wait_state("on", 40)

def test_backup_on_both_laptops_and_a_lost_drive(all):
    r, m, s, a, b, pc = all
    (a / "Film/Cuts").mkdir(parents=True); (a / "Film/Cuts/one.txt").write_text("one"); (a / "Film/Empty").mkdir()
    rel = f"{a.name}/Film"
    assert m.ask(do="both", path=rel, on=True) == {"id": m.n, "ok": True}
    safe = lambda l: next((k for k in l.status["kept"] if k["path"] == rel and k["both"] and not k["mine"] and k["state"] == "" and k["done"] == k["total"] > 0), None)
    wait(lambda: safe(m)); wait(lambda: safe(s))
    (b / "Film").rename(b / "Movie"); rel = f"{a.name}/Movie"
    wait(lambda: safe(m)); wait(lambda: safe(s))
    # The drive breaks, and an empty one takes its place.
    r.stop_pc()
    r.place.rename(r.dir / "broken")
    for d in ("Files", "System/Uploads", "System/Trash"): (r.place / d).mkdir(parents=True)
    (r.place / "System/drive.json").write_text('{"id":"new"}'); r.saved["drive"] = "new"
    r.start_pc(); m.wait_state("on", 40); s.wait_state("on", 40)
    wait(lambda: m.status["lost"] and s.status["lost"], 20)
    assert "ok" in m.ask(do="restore", on=True)
    assert (r.files / a.name / "Movie/Cuts/one.txt").read_text() == "one" and (r.files / a.name / "Movie/Empty").is_dir()
    wait(lambda: safe(m) and not m.status["lost"])
    assert "ok" in s.ask(do="restore", on=True)
    assert os.listdir(r.files / a.name / "Movie/Cuts") == ["one.txt"]
    wait(lambda: safe(s) and not s.status["lost"])
    m.ask(do="both", path=rel, on=False)
    for l in (m, s): wait(lambda: not list((l.home / "data/bmc/drive/kept/files").iterdir()), 20)

def test_second_drive(all):
    r, m, s, a, b, pc = all
    (a / "f.txt").write_text("one")
    second = r.dir / "F/BMC+ Backup"
    for d in ("Files", "Older"): (second / d).mkdir(parents=True)
    (second / "backup.json").write_text(json.dumps({"id": "b", "of": r.saved["drive"], "done": 0}))
    r.stop_pc(); r.saved["backup"] = [str(second), "b"]; r.start_pc()
    m.wait_state("on", 40); s.wait_state("on", 40)
    copy = second / "Files" / a.name
    wait(lambda: (copy / "f.txt").exists() and (copy / "f.txt").read_text() == "one", 20)
    (b / "f.txt").write_text("two, longer"); wait(lambda: (copy / "f.txt").read_text() == "two, longer", 20)
    assert [p.read_text() for p in (second / "Older").rglob("f.txt")] == ["one"]
    # A new drive filled from it comes back as the same drive, with nobody linking again.
    r.stop_pc(); r.place.rename(r.dir / "broken2")
    for d in ("Files", "System/Uploads", "System/Trash"): (r.place / d).mkdir(parents=True)
    (r.place / "System/drive.json").write_text(json.dumps({"id": r.saved["drive"]})); (r.place / "System/fill.json").write_text(json.dumps(str(second)))
    r.start_pc(); m.wait_state("on", 40)
    wait(lambda: (a / "f.txt").exists() and (a / "f.txt").read_text() == "two, longer", 30)
    assert not m.status["lost"]

def test_restart_and_unlink(all):
    r, m, s, a, b, pc = all
    (a / "x").write_text("x")
    m.stop(); assert not os.path.ismount(m.shared)
    m.start(); m.wait_state("on"); assert (a / "x").read_text() == "x"
    # Signing out shuts it.
    m.token = ""; m.stop(); m.start(); m.wait_state("signin", 40)
    with pytest.raises(OSError): (a / "x").read_text()
    m.token = "h.sam.s"; m.ask(do="token", token=m.token); m.wait_state("account", 40)
    m.token = "h.malakai.s"; m.ask(do="token", token=m.token); m.wait_state("on", 40)
    r.order({"do": "unlink", "id": next(l["id"] for l in r.saved["linked"] if l["person"] == "Malakai")})
    m.wait_state("unlinked"); assert os.listdir(m.shared) == []
    m.ask(do="unlink"); m.wait_state("new")
    assert not (m.home / "data/bmc/drive/link.json").exists()
    assert (b / "x").read_text() == "x"
