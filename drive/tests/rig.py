"""A pretend PC, a pretend external drive, a pretend BMC+ and two laptops, all on this computer."""
import http.server, json, os, pathlib, queue, re, shutil, signal, socket, subprocess, tempfile, threading, time

HERE = pathlib.Path(__file__).resolve().parent.parent
BIN = pathlib.Path(os.environ.get("BMC_BIN", HERE / "target/debug"))
FOUNDERS = {"h.malakai.s": ("00000000-0000-0000-0000-000000000001", "admin"), "h.sam.s": ("00000000-0000-0000-0000-000000000002", "admin"),
            "h.viewer.s": ("00000000-0000-0000-0000-000000000003", "user")}


class Bmc(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        who = FOUNDERS.get(self.headers.get("Authorization", "").removeprefix("Bearer "))
        if not who: code, body = 401, {}
        elif self.path == "/auth/v1/user": code, body = 200, {"id": who[0]}
        elif f"id=eq.{who[0]}&" in self.path: code, body = 200, [{"role": who[1]}]
        else: code, body = 404, {}
        b = json.dumps(body).encode()
        self.send_response(code); self.send_header("content-length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def log_message(self, *a): pass


class Rig:
    def __init__(self, pc=True):
        self.dir = pathlib.Path(tempfile.mkdtemp(prefix="bmc-rig-"))
        self.api = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Bmc)
        threading.Thread(target=self.api.serve_forever, daemon=True).start()
        self.place = self.dir / "E" / "BMC+ Shared"
        for d in ("Files", "System/Uploads", "System/Trash"): (self.place / d).mkdir(parents=True)
        (self.place / "System/drive.json").write_text('{"id":"test"}')
        self.files = self.place / "Files"
        self.saved = {"key": os.urandom(32).hex(), "name": "Home drive", "place": str(self.place), "drive": "test", "linked": [], "codes": []}
        self.env = {**os.environ, "BMC_DRIVE_NET": f"pretend:{self.dir}/book", "BMC_DRIVE_LOG": os.environ.get("BMC_DRIVE_LOG", "bmc_drive=info,bmc_drive_core=info,bmc_share=info")}
        self.laptops = []
        if pc: self.start_pc()

    def start_pc(self):
        self.pc = subprocess.Popen([BIN / "bmc-share", "--worker"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=self.env, stderr=open(self.dir / "pc.log", "a"))
        self.heard = queue.Queue()
        def hear(p, q):
            for l in p.stdout:
                r = json.loads(l)
                if isinstance(r, dict) and "Save" in (r.get("notice") or {}): self.saved.update(r["notice"]["Save"])
                q.put(r)
        threading.Thread(target=hear, args=(self.pc, self.heard), daemon=True).start()
        self.order({"saved": self.saved, "net": f"pretend:{self.dir}/book", "api": f"http://127.0.0.1:{self.api.server_port}"})
    def order(self, o): self.pc.stdin.write(json.dumps(o) + "\n"); self.pc.stdin.flush()
    def stop_pc(self): self.pc.stdin.close(); self.pc.wait(10)
    def code(self, person, lasting=False):
        self.order({"do": "make_code", "person": person, "lasting": lasting})
        while True:
            r = self.heard.get(timeout=10)
            if isinstance(r, dict) and "code" in r: return r["code"]
    def laptop(self, name, person, token):
        l = Laptop(self, name, token)
        c = self.code(person); time.sleep(1.5)
        r = l.ask(do="link", code=c, laptop=name)
        assert "ok" in r, r
        l.wait_state("on")
        return l
    def end(self):
        for l in self.laptops: l.stop()
        if hasattr(self, "pc"):
            try: self.stop_pc()
            except Exception: self.pc.kill()
        self.api.shutdown()
    def __enter__(self): return self
    def __exit__(self, t, *a):
        self.end()
        if t:
            for f in self.dir.glob("*.log"): print(f"--- {f.name}\n{f.read_text()[-3000:]}")
        shutil.rmtree(self.dir, ignore_errors=True)


class Laptop:
    def __init__(self, rig, name, token):
        self.rig, self.token, self.name = rig, token, name
        self.home = rig.dir / name; (self.home / "run").mkdir(parents=True)
        self.shared = self.home / "Shared"
        rig.laptops.append(self)
        self.start()
    def start(self):
        env = {**self.rig.env, "HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.home / "run"), "XDG_DATA_HOME": str(self.home / "data")}
        self.p = subprocess.Popen([BIN / "bmc-drive"], env=env, stderr=open(self.rig.dir / f"{self.name}.log", "a"))
        at = self.home / "run/bmc-drive"
        for _ in range(200):
            if at.exists(): break
            time.sleep(.05)
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(str(at))
        self.said, self.answers, self.status, self.n = [], {}, None, 0
        threading.Thread(target=self.hear, args=(self.s,), daemon=True).start()
    def send(self, o): self.s.sendall((json.dumps(o) + "\n").encode())
    def hear(self, s):
        for l in s.makefile():
            r = json.loads(l)
            if "say" not in r: self.answers[r["id"]] = r
            elif r["say"] == "token": self.send({"id": 0, "do": "token", "token": self.token})
            elif r["say"] == "status": self.status = r
            else: self.said.append(r)
    def ask(self, **o):
        self.n += 1; n = self.n; self.send({"id": n, **o})
        return wait(lambda: self.answers.pop(n, None), 60)
    def wait_state(self, state, t=30): wait(lambda: self.status and self.status["state"] == state, t)
    def stop(self):
        if self.p.poll() is None: self.p.send_signal(signal.SIGTERM); self.p.wait(15)


def wait(f, t=15):
    end = time.time() + t
    while time.time() < end:
        r = f()
        if r: return r
        time.sleep(.03)
    raise TimeoutError(f"nothing after {t} s")
