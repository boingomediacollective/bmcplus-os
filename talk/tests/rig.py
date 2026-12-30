"""Two pretend founders' laptops on this computer. Needs bmc-talk built with --features pretend."""
import json, os, pathlib, queue, struct, subprocess, threading, time

BIN = os.environ.get("BMC_TALK") or str(pathlib.Path(__file__).parents[1] / "target/debug/bmc-talk")
PRETEND = dict(mic="pretend", speaker="pretend", camera="pretend")


class Laptop:
    def __init__(self, folder, name, before=(), **env):
        self.folder, self.name, self.before, self.env = pathlib.Path(folder) / name, name, list(before), env
        self.folder.mkdir(parents=True, exist_ok=True)
        self.start()

    def start(self):
        self.said, self.q, self.items, self.files, self.friend, self.call, self.marks, self.frames = [], queue.Queue(), {}, {}, None, None, {}, {}
        env = dict(os.environ, **{"BMC_TALK_NET": os.environ.get("NET") or f"pretend:{self.folder.parent}/net", **self.env})
        self.p = subprocess.Popen([*self.before, BIN, "--dir", self.folder / "keep", "--run", self.folder / "run", "--downloads", self.folder / "down", "--name", self.name],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=open(self.folder / "log", "a"), env=env, text=True)
        threading.Thread(target=self.read, args=(self.p,), daemon=True).start()
        self.do("choose", **PRETEND)

    def read(self, p):
        for line in p.stdout:
            v = json.loads(line)
            if "chat" in v: self.items = {i["id"]: i for i in v["chat"]}
            if "item" in v: self.items[v["item"]["id"]] = v["item"]
            if "file" in v: self.files[v["file"]["id"], v["file"]["n"]] = v["file"]
            if "friend" in v: self.friend = v["friend"]
            if "call" in v: self.call = v["call"]
            if "marks" in v: self.marks = v["marks"]
            if "frame" in v: self.frames[v["frame"]] = self.frames.get(v["frame"], 0) + 1; continue
            if "level" in v: self.level = getattr(self, "level", {}); self.level[v["level"]["mine"]] = v["level"]["at"]; continue
            self.said.append(v)

    def do(self, what, **more):
        self.p.stdin.write(json.dumps(dict(do=what, **more)) + "\n"); self.p.stdin.flush()

    def heard(self, key):
        return [v[key] for v in self.said if key in v]

    def texts(self):
        return [i["text"] for i in sorted(self.items.values(), key=lambda i: (i["at"], i["seq"]))]

    def stop(self, kill=False):
        self.p.kill() if kill else self.p.stdin.close()
        self.p.wait(8)

    def picture(self, name):
        """width, height and how bright the middle of the newest picture is"""
        b = (self.folder / "run" / name).read_bytes(); n = struct.unpack("<Q", b[8:16])[0]; at = (n - 1) % 3
        w, h = struct.unpack("<II", b[16 + at * 16:24 + at * 16]); y = 64 + at * 1920 * 1200 * 3 // 2
        return w, h, b[y:y + w * h]


def until(check, seconds=12, why=""):
    end = time.time() + seconds
    while time.time() < end:
        if (r := check()): return r
        time.sleep(.05)
    raise AssertionError(why or "it never happened")


def link(a, b):
    n = len(a.heard("code")); a.do("code"); code = until(lambda: a.heard("code")[n:])[-1]
    b.do("link", code=code.lower())
    until(lambda: a.friend and b.friend and a.friend["on"] and b.friend["on"], why="they didn't connect")


def talk(a, b, **how):
    a.do("ring", **how); until(lambda: b.call and b.call["stage"] == "ringing")
    b.do("take", video=how.get("video", False))
    until(lambda: a.call and b.call and a.call["stage"] == b.call["stage"] == "talking")
