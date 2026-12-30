#!/usr/bin/env python3
"""Locks a virtual laptop with an encrypted drive, restarts it, unlocks it, and then really erases it. Nothing here touches this computer's drives.

  vm.py WORK [nvme|usb|cut]      nvme: a laptop's drive. usb: a stick, which can't discard. cut: the power goes in the middle of the erase

The start script, the kept folders, the drive's layout and the service are the real ones; BMC+ is the real SQL file in a throwaway database.
Needs root, docker, postgresql, qemu, cryptsetup, squashfs-tools. Set INSTALL to a checkout that has image/parts/install.
"""
import functools, hashlib, http.server, json, os, pathlib, re, shutil, socket, subprocess, sys, threading, time

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from database import ALEX, ROOT, SAM, Database

work, kind = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2] if len(sys.argv) > 2 else "nvme"
INSTALL = pathlib.Path(os.environ.get("INSTALL", ROOT))
base, me = work / "base", work / kind
me.mkdir(parents=True, exist_ok=True)
sh = functools.partial(subprocess.run, check=True)
PASSWORD, CODE, MARK = "correct horse 9", "ABCDE12345FGHJK67890MNPQR", b"FOUNDERS-ONLY-FILE-"
MIB = 1 << 20

TRY = """#!/usr/bin/python3
import json, os, pathlib, socket, subprocess, sys, time
def ask(q):
    s = socket.socket(socket.AF_UNIX); s.connect("/run/bmcplus/lost.sock"); s.sendall(json.dumps(q).encode() + b"\\n"); return s.makefile().readline().strip()
out = open("/dev/ttyS1", "w", buffering=1)
print("WHO", ask({"do": "who"}), file=out)
home = pathlib.Path("/home/founder/film.txt")
print("FILE", home.exists() and home.read_text()[:19], file=out)
print("PRIVATE", oct(os.stat("/var/lib/bmcplus/lost").st_mode & 0o777), file=out)
last = None
while True:
    now = pathlib.Path("/run/bmcplus/lost.json").read_text()
    if now != last: print("STATE", now, file=out); last = now
    ask({"do": "look"})
    time.sleep(2)
"""


def build():
    if (base / "system.img").exists():
        return
    ctx = work / "ctx"
    shutil.rmtree(ctx, ignore_errors=True)
    for name, src in (("files", INSTALL / "image/files"), ("install", INSTALL / "image/parts/install/files"), ("lost", ROOT / "image/parts/lost/files")):
        shutil.copytree(src, ctx / name, symlinks=True)
    # Only what starting needs, so the test stays small.
    keep = ("usr/share/initramfs-tools", "etc/initramfs-tools", "etc/udev/rules.d", "usr/lib/bmcplus/keep.d", "usr/lib/bmcplus/may-write", "usr/lib/bmcplus/lost", "etc/systemd/system/bmcplus-lost.service")
    for d in ("files", "install"):
        for p in [p for p in (ctx / d).rglob("*") if p.is_file() or p.is_symlink()]:
            if not str(p.relative_to(ctx / d)).startswith(keep):
                p.unlink()
    t = ctx / "test"
    for p, text in {
        "usr/lib/try": TRY,
        "usr/lib/lost-try": "#!/usr/bin/python3\nimport functools, importlib.machinery, importlib.util\nl = importlib.machinery.SourceFileLoader('lost', '/usr/lib/bmcplus/lost'); m = importlib.util.module_from_spec(importlib.util.spec_from_loader('lost', l)); l.exec_module(m)\n"
                            "m.Lost = functools.partial(m.Lost, api='http://' + [w for w in open('/proc/cmdline').read().split() if w.startswith('site=')][0][5:]); m.main()\n",
        "etc/systemd/system/bmcplus-lost.service.d/try.conf": "[Service]\nExecStart=\nExecStart=/usr/lib/lost-try\n",
        "etc/systemd/system/try.service": "[Unit]\nAfter=bmcplus-lost.service\n[Service]\nExecStart=/usr/lib/try\nRestart=on-failure\n[Install]\nWantedBy=graphical.target\n",
        "etc/systemd/network/a.network": "[Match]\nName=en*\n[Network]\nDHCP=ipv4\n"}.items():
        (t / p).parent.mkdir(parents=True, exist_ok=True)
        (t / p).write_text(text)
        (t / p).chmod(0o755 if p.startswith("usr/lib") else 0o644)
    ca = os.environ.get("CA")          # a computer behind a proxy brings its own certificates
    text = (ROOT / "tests/lost/vm.Dockerfile").read_text()
    if ca:
        shutil.copy(ca, ctx / "ca.crt")
        text = text.replace("ENV DEB", 'COPY ca.crt /etc/ssl/certs/ca-certificates.crt\nRUN sed -i "s#http://#https://#g" /etc/apt/sources.list.d/*.sources\nENV DEB', 1)
    (ctx / "Dockerfile").write_text(text)
    sh(["docker", "build", "-q", "--network", "host", "-t", "bmc-lost-try", str(ctx)], stdout=subprocess.DEVNULL)
    base.mkdir(exist_ok=True)
    c = sh(["docker", "create", "bmc-lost-try", "true"], capture_output=True, text=True).stdout.strip()
    for f in ("vmlinuz", "initrd.img"):
        sh(["docker", "cp", "-q", f"{c}:/{f}", str(base / f)])
    sh(f"docker export {c} | mksquashfs - {base}/new.img -tar -comp zstd -Xcompression-level 3 -b 256K -quiet -no-progress -noappend -e boot -e vmlinuz -e initrd.img -e .dockerenv -e usr/share/doc", shell=True)
    sh(["docker", "rm", c], stdout=subprocess.DEVNULL)
    (base / "new.img").rename(base / "system.img")


def make_drive():
    """The same layout as the installer makes. This computer can't open encrypted drives, so the contents are encrypted here by hand."""
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    tree = me / "tree"
    shutil.rmtree(tree, ignore_errors=True)
    (tree / "systems/a").mkdir(parents=True)
    os.link(base / "system.img", tree / "systems/a/system.img")
    (tree / "keep/home/founder").mkdir(parents=True)
    (tree / "keep/home/founder/film.txt").write_bytes(MARK * 200000)
    size = 1400 * MIB
    fs = me / "fs.img"
    with open(fs, "wb") as f:
        f.truncate(size)
    sh(["mkfs.ext4", "-q", "-F", "-d", str(tree), str(fs)])
    drive, part = me / "drive.img", me / "part.img"
    key = os.urandom(64)
    (me / "key").write_bytes(key)
    with open(part, "wb") as f:
        f.truncate(size + 16 * MIB)
    luks = ["cryptsetup", "--batch-mode", "--pbkdf", "argon2id", "--pbkdf-memory", "65536", "--iter-time", "200"]
    sh([*luks, "luksFormat", "--type", "luks2", "--cipher", "aes-xts-plain64", "--key-size", "512", "--sector-size", "4096", "--label", "bmcOS", "--volume-key-file", str(me / "key"), "--key-file", "-", str(part)], input=PASSWORD.encode())
    (me / "pw").write_text(PASSWORD)
    sh([*luks, "luksAddKey", "--key-file", str(me / "pw"), str(part), "-"], input=CODE.encode())
    if kind == "usb":
        sh(["cryptsetup", "config", str(part), "--label", "bmcOS-usb"])
    with open(fs, "rb") as i, open(part, "r+b") as o:
        o.seek(16 * MIB)
        for n in range(size // 4096):
            b = i.read(4096)
            if b.count(0) == 4096:
                o.seek(4096, 1)
                continue
            # dm-crypt counts in 512-byte steps, also with larger sectors
            e = Cipher(algorithms.AES(key), modes.XTS((n * 8).to_bytes(16, "little"))).encryptor()
            o.write(e.update(b))
    first, second = 64, 128
    with open(drive, "wb") as f:
        f.truncate((first + second + 16 + size // MIB + 2) * MIB)
    sh(["sfdisk", "-q", str(drive)], input=f"label: gpt\nstart={2048}, size={first}M, type=U, name=bmcOS-start\nsize={second}M, type=L, name=bmcOS-recovery\nsize={16 + size // MIB}M, type=CA7D7CCB-63ED-4C53-861C-1742536059CC, name=bmcOS\n", text=True)
    at = json.loads(sh(["sfdisk", "-J", str(drive)], capture_output=True, text=True).stdout)["partitiontable"]["partitions"]
    start = at[2]["start"] * 512
    sh(["dd", f"if={part}", f"of={drive}", "bs=1M", f"seek={start // MIB}", "conv=notrunc,sparse", "status=none"])
    # The first two hold random data; they must come out exactly as they went in.
    with open(drive, "r+b") as f:
        f.seek(MIB); f.write(os.urandom(8 * MIB))
        f.seek(at[1]["start"] * 512); f.write(os.urandom(8 * MIB))
    if kind == "usb":     # a stick starts from its first partition
        fat = me / "fat.img"
        fat.unlink(missing_ok=True)
        with open(fat, "wb") as f:
            f.truncate(first * MIB)
        sh(["mkfs.fat", "-n", "BMCPLUS", "-i", "ABCD1234", str(fat)], stdout=subprocess.DEVNULL)
        sh(["dd", f"if={fat}", f"of={drive}", "bs=1M", "seek=1", "conv=notrunc", "status=none"])
    uuid = sh(["cryptsetup", "luksUUID", str(part)], capture_output=True, text=True).stdout.strip()
    shutil.rmtree(tree); fs.unlink(); part.unlink()
    return drive, start, uuid


class Site:
    """Passes the laptop's questions on to the database, the way BMC+ does."""

    def __init__(self, db):
        site = self
        self.slow = threading.Event()

        class H(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                assert self.path == "/rest/v1/rpc/os_laptop_check"
                out = db.call(None, "os_laptop_check", **b)
                if b.get("done") == "erasing":
                    site.slow.set()
                self.send_response(200); self.end_headers(); self.wfile.write(out.encode())

            def log_message(self, *_): pass
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
        self.port = self.server.server_port
        threading.Thread(target=self.server.serve_forever, daemon=True).start()


class Laptop:
    def __init__(self, drive, uuid, port, online=True, password=PASSWORD):
        self.said = me / "said.txt"; self.said.write_text("")
        self.console = me / "console.txt"; self.console.write_text("")
        door = me / "tty"; door.unlink(missing_ok=True)
        dev = (["-device", "nvme,drive=d,serial=laptop,discard_granularity=4096"] if kind != "usb" else ["-device", "qemu-xhci,id=x", "-device", "usb-storage,bus=x.0,drive=d,removable=on"])
        accel = "kvm" if os.access("/dev/kvm", os.W_OK) else "tcg,thread=multi,tb-size=512"
        self.vm = subprocess.Popen(["qemu-system-x86_64", "-machine", "q35", "-accel", accel, "-cpu", "max", "-smp", "2", "-m", "1536", "-display", "none", "-kernel", base / "vmlinuz", "-initrd", base / "initrd.img",
            "-append", f"boot=bmcplus bmcplus.disk={uuid} bmcplus.slot=a console=ttyS0 panic=5 site=10.0.2.2:{port} systemd.show_status=0 loglevel=4",
            "-drive", f"id=d,if=none,format=raw,file={drive},discard=unmap,cache=unsafe", *dev,
            "-nic", "user,model=virtio-net-pci" if online else "none", "-serial", f"unix:{door},server,nowait", "-serial", f"file:{self.said}"])
        for _ in range(100):
            if door.exists(): break
            time.sleep(.1)
        self.tty = socket.socket(socket.AF_UNIX); self.tty.connect(str(door))
        threading.Thread(target=self.listen, daemon=True).start()
        if password:
            self.wait(self.console, r"assword:", 120)
            time.sleep(1)
            self.tty.sendall(password.encode() + b"\n")

    def listen(self):
        with open(self.console, "ab") as f:
            while True:
                try: b = self.tty.recv(4096)
                except OSError: return
                if not b: return
                f.write(b); f.flush()

    def wait(self, file, want, seconds):
        end = time.time() + seconds
        while time.time() < end:
            if m := re.search(want, file.read_text(errors="replace")):
                return m
            time.sleep(.3)
        raise SystemExit(f"never saw {want!r}\n--- said\n{self.said.read_text()}\n--- console\n{self.console.read_text(errors='replace')[-3000:]}")

    def heard(self, want, seconds=150): return self.wait(self.said, want, seconds)
    def cut(self): self.vm.kill(); self.vm.wait()


def ok(text): print(f"{time.time() - began:5.0f}s  ok: {text}", flush=True)


def digest(drive, start):
    with open(drive, "rb") as f:
        return hashlib.sha256(f.read(start)).hexdigest()


def until(what, seconds=60):
    end = time.time() + seconds
    while time.time() < end:
        if v := what(): return v
        time.sleep(.3)
    raise SystemExit("took too long")


began = time.time()
build(); ok("the small bmcOS is made")
drive, start, uuid = make_drive()
before = digest(drive, start)
with open(drive, "rb") as f:
    f.seek(start); assert f.read(6) == b"LUKS\xba\xbe"
db = Database()
try:
    site = Site(db)
    state = lambda: db.sql("select state || ' ' || did from public.os_laptops")
    l = Laptop(drive, uuid, site.port)
    who = json.loads(l.heard(r"WHO (\{.*\})")[1])
    l.heard("FILE FOUNDERS-ONLY-FILE"); l.heard("PRIVATE 0o700")
    assert who["kind"] == ("usb" if kind == "usb" else "laptop"), who
    ok("it starts with its password, and its files are there")
    db.call(SAM, "os_laptop_join", laptop=who["id"], new_print=who["print"], new_name="Sam’s laptop", new_model="Virtual", new_kind=who["kind"], new_version="")
    until(lambda: db.sql("select last_seen is not null from public.os_laptops") == "t")
    if kind == "nvme":
        db.call(ALEX, "os_laptop_lock", laptop=who["id"], new_message="Please call us")
        l.heard(r'STATE \{"locked": true, "erasing": false, "message": "Please call us"\}')
        until(lambda: state() == "lock locked"); ok("locked from afar, and BMC+ knows")
        time.sleep(1); l.cut()
        l = Laptop(drive, uuid, site.port, online=False)
        assert json.loads(l.heard(r"STATE (\{.*\})")[1])["locked"]; ok("still locked after a power cut, without internet")
        l.cut()
        l = Laptop(drive, uuid, site.port)
        assert json.loads(l.heard(r"STATE (\{.*\})")[1])["locked"]
        db.call(SAM, "os_laptop_release", laptop=who["id"])
        l.heard(r'STATE \{"locked": false'); ok("unlocked by a founder")
    ticket = db.call(ALEX, "os_laptop_erase_ask", laptop=who["id"])
    time.sleep(3); assert state() == "fine", state(); assert l.vm.poll() is None; ok("the first confirmation alone does nothing")
    db.call(ALEX, "os_laptop_erase", laptop=who["id"], ticket=ticket, typed_name="Sam’s laptop")
    if kind == "cut":
        site.slow.wait(60); l.cut(); ok("power cut the moment the erase began, BMC+ says: " + state())
        with open(drive, "rb") as f:
            f.seek(start); whole = f.read(6) == b"LUKS\xba\xbe"
        if whole:
            l = Laptop(drive, uuid, site.port, online=False)     # carries on without internet, if the password opens it at all
            until(lambda: l.vm.poll() is not None or "isn’t right" in l.console.read_text(errors="replace"), 150)
            l.cut(); ok("after the restart: " + ("it finished by itself and turned off" if "isn’t right" not in l.console.read_text(errors="replace") else "the password opens nothing"))
        else:
            ok("the header was gone already")
    else:
        until(lambda: state() == "erase erased", 90); ok("BMC+ says erased")
        l.vm.wait(60); ok("it turned itself off")
    # ---- What is left on the drive ----
    assert digest(drive, start) == before; ok("the start and recovery partitions are exactly as they were")
    part = me / "after.img"
    sh(["dd", f"if={drive}", f"of={part}", "bs=1M", f"skip={start // MIB}", "conv=sparse", "status=none"])
    for secret in (PASSWORD, CODE):
        r = subprocess.run(["cryptsetup", "open", "--test-passphrase", "--key-file", "-", str(part)], input=secret.encode(), capture_output=True)
        assert r.returncode, "it still opens!"
    r = subprocess.run(["cryptsetup", "--batch-mode", "repair", str(part)], capture_output=True)
    assert subprocess.run(["cryptsetup", "isLuks", str(part)]).returncode; ok("neither the password nor the recovery code opens it, and the header can't be repaired")
    raw = part.read_bytes()
    left = len(raw[16 * MIB:]) - raw[16 * MIB:].count(0)
    ok(f"{left / MIB:.1f} MB of scrambled data left on the drive" + (" (a stick that can't discard keeps it, unreadable)" if kind == "usb" else ""))
    if kind == "nvme":
        assert left < 5 * MIB, "the drive was not discarded"
        l = Laptop(drive, uuid, site.port, password="")
        l.wait(l.console, "was erased", 120); l.cut(); ok("the next start says it was erased")
    part.unlink()
    print("PASSED", kind)
finally:
    try: l.cut()
    except NameError: pass
    db.close()
    drive.unlink()
