#!/usr/bin/env python3
"""Two of the real program on one network, and a visitor who doesn't play fair.   live.py BMC_PHONE"""
import hashlib, http.client, json, os, pathlib, queue, ssl, subprocess, sys, tempfile, threading, time

BIN = sys.argv[1]
top = pathlib.Path(tempfile.mkdtemp(prefix="bmcphone"))
bad = 0


def check(what, ok, more=""):
    global bad
    print("ok  " if ok else "BAD ", what, "" if ok else more, flush=True)
    bad += not ok


class Side:
    def __init__(self, name, port, **me):
        self.home = top / name; self.box = self.home / "Downloads"; self.box.mkdir(parents=True)
        env = dict(os.environ, BMC_PHONE_PORT=str(port), BMC_PHONE_GROUP="53917", BMC_PHONE_CAMERA_PORT=str(port + 100), BMC_PHONE_CAMERA=str(self.home / "frame"))
        self.port, self.said = port, queue.Queue()
        self.p = subprocess.Popen([BIN, str(self.home / "keep")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env, text=True, bufsize=1)
        threading.Thread(target=lambda: [self.said.put(json.loads(l)) for l in self.p.stdout], daemon=True).start()
        self.me = dict(do="me", name=name, folder=str(self.box), on=True, locked=False); self.set(**me)

    def set(self, **me): self.me.update(me); self.do(**self.me)
    def do(self, **o): self.p.stdin.write(json.dumps(o) + "\n")

    def hear(self, kind, fits=lambda v: True, wait=8):
        until = time.time() + wait
        while (left := until - time.time()) > 0:
            try: v = self.said.get(timeout=left)
            except queue.Empty: break
            if kind in v and fits(v[kind]): return v[kind]


loose = ssl.create_default_context(); loose.check_hostname = False; loose.verify_mode = ssl.CERT_NONE


def ask(port, path, body=b"", method="POST", length=None):
    c = http.client.HTTPSConnection("127.0.0.1", port, context=loose, timeout=8)
    try:
        c.request(method, path, body=body if isinstance(body, bytes) else json.dumps(body), headers={} if length is None else {"Content-Length": str(length)})
        r = c.getresponse(); return r.status, r.read()
    finally: c.close()


def offer(files, who="Visitor"): return {"info": {"alias": who, "version": "2.0", "fingerprint": "x", "port": 1, "protocol": "https"}, "files": {k: dict(id=k, fileType="application/octet-stream", **f) for k, f in files.items()}}


def later(f):
    q = queue.Queue(); threading.Thread(target=lambda: q.put(f()), daemon=True).start(); return q


try:
    a, b = Side("Laptop", 53417), Side("Phone", 53418)
    API = "/api/localsend/v2"
    a.do(do="look", on=True)
    near = a.hear("near", lambda l: any(n["name"] == "Phone" for n in l))
    check("finds the other one", near)
    to = next(n["id"] for n in near or [{"id": "", "name": "Phone"}] if n["name"] == "Phone")

    src = top / "src"; (src / "Trip" / "day 1").mkdir(parents=True)
    (src / "clip.bin").write_bytes(os.urandom(60 << 20)); (src / "empty.txt").write_text(""); (src / "Trip" / "é a.jpg").write_bytes(b"1" * 1000); (src / "Trip" / "day 1" / "b.jpg").write_bytes(b"2" * 2000)
    os.symlink("/etc/passwd", src / "Trip" / "link"); os.utime(src / "clip.bin", (1.7e9, 1.7e9))
    (b.box / "clip.bin").write_text("mine")
    a.do(do="send", id="s1", to=to, paths=[str(src / n) for n in ("clip.bin", "empty.txt", "Trip")])
    q = b.hear("ask")
    check("asks before anything arrives", q and q["who"] == "Laptop" and q["count"] == 4 and len(list(b.box.iterdir())) == 1, q)
    t = time.time(); b.do(do="answer", id=q["id"], yes=True)
    r = b.hear("moving", lambda m: m["state"] in ("done", "failed"), 30); sent = a.hear("moving", lambda m: m["state"] in ("done", "failed"), 30)
    print(f"     60 MB in {time.time() - t:.1f} s")
    check("everything arrives", r and r["state"] == "done" and r["saved"] == 4 and sent and sent["state"] == "done", (r, sent))
    got = b.box / "clip (2).bin"
    check("the same bytes, beside the old file, with its date", got.exists() and got.read_bytes() == (src / "clip.bin").read_bytes() and (b.box / "clip.bin").read_text() == "mine" and int(got.stat().st_mtime) == 1700000000)
    check("folders stay folders, links stay home", (b.box / "Trip" / "é a.jpg").exists() and (b.box / "Trip" / "day 1" / "b.jpg").exists() and not (b.box / "Trip" / "link").exists())

    a.do(do="send", id="s2", to=to, paths=[str(src / "clip.bin")]); q = b.hear("ask"); b.do(do="answer", id=q["id"], yes=False)
    m = a.hear("moving", lambda m: m["state"] not in ("asking", "going")); check("no means no", m and m.get("why") == "no", m)
    a.do(do="send", id="s3", to=to, paths=[str(src / "clip.bin")]); q = b.hear("ask"); a.do(do="stop", id="s3")
    check("the question goes when the sender stops", b.hear("gone") == q["id"])
    a.do(do="send", id="s4", to=to, text="https://watch.bmcplus.tv\nhi"); m = b.hear("text"); check("a message", m and m["text"].endswith("\nhi"), m)
    say = lambda: ask(b.port, API + "/prepare-upload", {"info": {"alias": "Loud"}, "files": {"0": {"id": "0", "fileName": "m.txt", "size": 2, "fileType": "text/plain", "preview": "hi"}}})[0]
    time.sleep(2.1); check("messages can't flood the screen", (say(), say()) == (204, 429))
    check("which counts as sent", (a.hear("moving", lambda m: m["id"] == "s4" and m["state"] == "done")))
    a.do(do="send", id="s5", to="0" * 64, paths=[str(src / "clip.bin")]); m = a.hear("moving", lambda m: m["id"] == "s5"); check("someone who left", m and m.get("why") == "gone", m)

    # A visitor who doesn't play fair.
    P = b.port
    before = {p for p in top.rglob("*")}
    evil = {"1": dict(fileName="../../../evil.txt", size=4), "2": dict(fileName="/etc/evil", size=4), "3": dict(fileName="..\\..\\x\\.bashrc", size=4), "4": dict(fileName="a\u202egpj.exe", size=4), "5": dict(fileName="short", size=10), "6": dict(fileName="sum", size=4, sha256="0" * 64)}
    w = later(lambda: ask(P, API + "/prepare-upload", offer(evil))); q = b.hear("ask"); check("one question at a time", ask(P, API + "/prepare-upload", offer({"1": dict(fileName="x", size=1)}))[0] == 409)
    check("upload before a yes is refused", ask(P, f"{API}/upload?sessionId=&fileId=1&token=")[0] == 400 and ask(P, f"{API}/upload?sessionId=a&fileId=1&token=b", b"evil")[0] == 403)
    b.do(do="answer", id=q["id"], yes=True); s = json.loads(w.get(timeout=8)[1]); up = lambda i, body, tok=None, **k: ask(P, f"{API}/upload?sessionId={s['sessionId']}&fileId={i}&token={tok or s['files'][i]}", body, **k)[0]
    check("a wrong key is refused", up("1", b"evil", "f" * 32) == 403)
    check("the right one isn't", up("1", b"evil") == 200 and up("2", b"evil") == 200 and up("3", b"evil") == 200 and up("4", b"evil") == 200)
    check("not twice", up("1", b"evil") == 403)
    try: c = up("5", b"x" * 5000000)
    except OSError: c = 400       # it hung up on us, which is fine too
    check("more than announced is refused", c == 400); check("a wrong checksum is refused", up("6", b"evil") == 422)
    m = b.hear("moving", lambda m: m["state"] in ("done", "failed")); check("the end says what failed", m and m["saved"] == 4 and m["failed"] == 2, m)
    new = {str(p.relative_to(b.box)) for p in {p for p in top.rglob("*")} - before}
    check("everything stayed in Downloads", new == {"evil.txt", "etc", "etc/evil", "x", "x/_bashrc", "agpj.exe"}, new)
    check("nothing half done is left", not list(b.box.rglob(".*.part")))
    b.set(locked=True); time.sleep(.3); check("a locked laptop says no", ask(P, API + "/prepare-upload", offer({"1": dict(fileName="x", size=1)}))[0] == 403); b.set(locked=False)
    check("too big for the drive", ask(P, API + "/prepare-upload", offer({"1": dict(fileName="x", size=1 << 60)}))[0] == 500 and b.hear("full"))
    check("junk", ask(P, API + "/prepare-upload", b"{")[0] == 400 and ask(P, API + "/prepare-upload", offer({"1": dict(fileName="x", size=-1)}))[0] == 400 and ask(P, "/../../etc/passwd", method="GET")[0] == 404)
    b.set(on=False); time.sleep(1.5)
    try: ask(P, API + "/info", method="GET"); c = True
    except OSError: c = False
    check("off means closed", not c)
    b.p.kill(); a.p.stdin.close(); a.p.wait(5); check("ends with the desktop", a.p.returncode == 0)
finally:
    for x in ("a", "b"):
        if x in globals(): globals()[x].p.kill()
    subprocess.run(["rm", "-rf", str(top)])
sys.exit(bad > 0)
