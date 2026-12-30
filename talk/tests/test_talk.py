import json, os, time
import pytest
from rig import Laptop, link, talk, until


@pytest.fixture
def two(tmp_path):
    a, b = Laptop(tmp_path, "Sam"), Laptop(tmp_path, "Alex")
    yield a, b
    for l in (a, b):
        if l.p.poll() is None: l.p.kill()
        bad = [x for x in (l.folder / "log").read_text().splitlines() if "panicked" in x]
        assert not bad, bad


def test_linking_and_messages(two):
    a, b = two
    a.do("say", text="too early"); until(lambda: a.heard("oops"))
    b.do("link", code="ABCD"); assert "16" in until(lambda: b.heard("why"))[-1]
    link(a, b)
    assert a.friend["name"] == "Alex" and b.friend["name"] == "Sam"
    a.do("say", text="Hello"); until(lambda: b.texts() == ["Hello"])
    until(lambda: a.marks["have"] == 1)
    assert b.marks["unread"] == 1
    b.do("seen"); until(lambda: a.marks["read"] == 1 and b.marks["unread"] == 0)
    there = next(iter(b.items))
    b.do("mark", id=there, mark="🔥"); b.do("say", text="Hi!", reply=there); b.do("typing", on=True)
    until(lambda: a.texts() == ["Hello", "Hi!"] and a.heard("typing"))
    mine = next(i for i in a.items if a.items[i]["mine"])
    assert a.items[mine]["theirs"] == "🔥"
    a.do("edit", id=mine, text="Hello you"); until(lambda: b.items[there]["text"] == "Hello you")
    b.do("edit", id=there, text="not mine"); until(lambda: b.heard("oops"))
    a.do("drop", id=mine); until(lambda: b.items[there]["gone"])
    a.do("say", card=dict(page="shows", id="s1", name="The Beginning")); until(lambda: any(i["card"] for i in b.items.values()))


def test_written_while_the_other_is_off(two):
    a, b = two; link(a, b)
    b.stop(kill=True)
    for n in range(30): a.do("say", text=str(n))
    until(lambda: len(a.items) == 30)
    b.start(); until(lambda: b.texts() == [str(n) for n in range(30)], 25)
    until(lambda: a.marks["have"] == 30)
    a.stop(); a.start(); until(lambda: len(a.items) == 30 and a.friend["on"], 25)


def test_files(two, tmp_path):
    a, b = two; link(a, b)
    big, pic = tmp_path / "cut one.mov", tmp_path / "still.png"
    big.write_bytes(os.urandom(30_000_000)); pic.write_bytes(os.urandom(5000))
    a.do("say", text="look", files=[str(big), str(pic), ])
    until(lambda: b.items); i = next(iter(b.items))
    until(lambda: b.files.get((i, 1), {}).get("state") == "here", why="a picture comes by itself")
    assert (i, 0) not in b.files
    b.do("fetch", id=i, n=0, keep=True); f = until(lambda: b.files.get((i, 0), {}).get("state") == "here" and b.files[i, 0], 30)
    assert f["path"].endswith("down/cut one.mov") and open(f["path"], "rb").read() == big.read_bytes()
    b.do("fetch", id=i, n=1, keep=True); until(lambda: (b.folder / "down/still.png").exists())
    # Changed or gone since: said plainly, nothing half-made in Downloads.
    a.do("say", text="again", files=[str(big)]); j = until(lambda: next((k for k in b.items if b.items[k]["text"] == "again"), None))
    big.write_bytes(b"short"); b.do("fetch", id=j, n=0, keep=True)
    until(lambda: "changed" in b.files.get((j, 0), {}).get("why", ""))
    big.unlink(); b.do("fetch", id=j, n=0, keep=True)
    until(lambda: "anymore" in b.files[j, 0].get("why", ""))
    assert len(list((b.folder / "down").iterdir())) == 2
    a.do("say", files=[str(tmp_path)]); until(lambda: any("ZIP" in o for o in a.heard("oops")))


def test_a_call(two):
    a, b = two; link(a, b)
    talk(a, b, video=True)
    until(lambda: a.frames.get("them", 0) > 20 and b.frames.get("them", 0) > 20 and a.frames.get("me", 0) > 20, 20, "no moving picture")
    w, h, y = b.picture("them"); assert w / h == pytest.approx(16 / 9, abs=.02) and max(y) > 200
    until(lambda: b.level.get(False, 0) > .5, why="no sound came over")
    a.do("mic", on=False); until(lambda: not b.call["them"]["mic"] and b.level[False] < .1)
    a.do("screen", node=0, width=1920, height=1080, whole=True); a.do("sound", on=True)
    until(lambda: b.call["them"]["screen"] and b.call["them"]["sound"] and b.frames.get("screen", 0) > 10, 20)
    assert b.picture("screen")[:2] == (1920, 1080)
    a.do("noscreen"); until(lambda: not b.call["them"]["screen"] and not b.call["them"]["sound"])
    a.do("camera", on=False); until(lambda: not b.call["them"]["camera"])
    a.do("camera", on=True); n = b.frames["them"]; until(lambda: b.frames["them"] > n + 10)
    a.do("say", text="while talking"); until(lambda: "while talking" in b.texts())
    b.do("end"); until(lambda: a.call is None and b.call is None)
    until(lambda: any(i["call"] == "talked" for i in b.items.values()))
    assert not (b.folder / "run/them").exists()


def test_not_answered(two):
    a, b = two; link(a, b)
    a.do("ring"); until(lambda: b.call); b.do("end")
    until(lambda: a.call is None); assert a.heard("over")[-1] == "ended"
    a.do("ring"); until(lambda: b.call); a.do("end"); until(lambda: b.call is None)
    until(lambda: sum(i["call"] != "" for i in b.items.values()) == 2)
    # Both at once is a yes from both.
    a.do("ring", video=False); b.do("ring", video=False)
    until(lambda: a.call and b.call and a.call["stage"] == b.call["stage"] == "talking" and a.call["id"] == b.call["id"])
    b.stop(kill=True); until(lambda: a.call and a.call["lost"], 30); until(lambda: a.call is None, 35)


def test_helping_takes_a_yes(two):
    a, b = two; link(a, b); talk(a, b)
    move = dict(input={"move": [.5, .5]})
    a.do("input", **move); a.do("help", say="ask"); until(lambda: b.call["help"] == "askedme")
    a.do("input", **move)
    b.do("help", say="yes"); time.sleep(.4); assert b.call["help"] == "askedme", "not without sharing the whole screen"
    b.do("screen", node=0, width=1920, height=1080, whole=True); b.do("help", say="yes")
    until(lambda: a.call["help"] == "theirs" and b.call["help"] == "mine")
    assert not b.heard("input")
    a.do("input", **move); a.do("input", input={"key": [30, True]}); a.do("input", input={"key": [116, True]}); a.do("input", input={"move": [5, .5]})
    until(lambda: len(b.heard("input")) == 2); time.sleep(.3); assert b.heard("input") == [{"move": [.5, .5]}, {"key": [30, True]}]
    b.do("noscreen"); until(lambda: a.call["help"] == b.call["help"] == "")
    a.do("input", **move); time.sleep(.3); assert len(b.heard("input")) == 2
    b.do("help", say="offer"); until(lambda: a.call["help"] == "offeredme"); a.do("help", say="no"); until(lambda: b.heard("helpover") and b.heard("helpover")[-1] == "no")


def test_removing(two, tmp_path):
    a, b = two; link(a, b)
    a.do("say", text="kept"); until(lambda: b.items)
    a.do("unlink"); until(lambda: b.heard("removed") and b.friend is None and a.friend is None)
    assert b.texts() == ["kept"] and next(iter(b.items.values()))["old"]
    c = Laptop(tmp_path, "Stranger")
    try:
        link(a, b); a.do("say", text="new"); until(lambda: b.texts() == ["kept", "new"])
        # A third laptop that knows the address, but was never linked, gets nowhere.
        part = c.folder / "keep/1"; part.mkdir(parents=True)
        key = json.loads((b.folder / "keep/2/state").read_text())["them"]
        (part / "state").write_text(json.dumps(dict(them=key, name="Sam", have=0, read=0, seen=0, mine={}, theirs={})))
        c.stop(); c.start(); time.sleep(3)
        assert not (c.friend and c.friend["on"]) and b.friend["on"] and a.friend["on"]
    finally: c.p.kill()
