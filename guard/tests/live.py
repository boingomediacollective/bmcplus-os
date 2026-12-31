"""Starts the real service on this computer (as root) and tries it with harmless files.
Usage: live.py BMC_GUARD.  Needs the users founder and bmcjudge, and a harmless Windows program is made on the spot."""
import json, os, pwd, shutil, signal, socket, struct, subprocess, sys, tempfile, threading, time

guard = os.path.abspath(sys.argv[1])
who = pwd.getpwnam("founder")
home = who.pw_dir
top = tempfile.mkdtemp(prefix="bmcguard")
os.chmod(top, 0o755)
run, state = top + "/run", top + "/var/guard"
os.makedirs(run); os.makedirs(state, 0o700); os.makedirs(top + "/var/guard-list")
shutil.copy(guard, top + "/bmc-guard"); guard = top + "/bmc-guard"
play = home + "/guardtest"
failed = []

def says(ok, what):
    print(("ok    " if ok else "FAILED ") + what, flush=True)
    if not ok: failed.append(what)
def until(f, most=15):
    end = time.time() + most
    while time.time() < end:
        if f(): return True
        time.sleep(.05)
    return False
def as_founder(cmd, **k): return subprocess.run(cmd, user="founder", group="founder", extra_groups=[], cwd=home, capture_output=True, text=True, **k)
def write(path, data):
    """As the person, the way a download arrives: under another name first."""
    os.makedirs(os.path.dirname(path), exist_ok=True); os.chown(os.path.dirname(path), who.pw_uid, who.pw_gid)
    subprocess.run(["sh", "-c", 'cat > "$1.part" && mv "$1.part" "$1" 2>/dev/null', "sh", path], user="founder", group="founder", input=data)

# A pretend lock whose PIN is 1234.
lock = socket.socket(socket.AF_UNIX); lock.bind(top + "/lock.sock"); lock.listen()
def locks():
    while True:
        c, _ = lock.accept()
        q = json.loads(c.makefile().readline())
        a = {"state": {"set": True, "pin": 4}}
        if q["do"] == "check": a.update({"open": True} if (q["secret"], q["pin"]) == ("1234", True) else {"problem": "That PIN isn’t right."})
        c.sendall(json.dumps(a).encode() + b"\n"); c.close()
threading.Thread(target=locks, daemon=True).start()

# A pretend model that goes by size: over 60 kB is harmful, over 40 kB odd.
def program(size):
    head = bytearray(512)
    head[0:2] = b"MZ"; struct.pack_into("<I", head, 60, 64)
    head[64:68] = b"PE\0\0"; struct.pack_into("<HHIIIHH", head, 68, 0x14c, 1, int(time.time()), 0, 0, 224, 0x102)
    struct.pack_into("<HBBIIIIIIIII", head, 88, 0x10b, 14, 0, 512, 0, 0, 0x1000, 0x1000, 0x2000, 0x400000, 0x1000, 512)
    struct.pack_into("<IIII", head, 144, 0x100000, 512, 0, 3); struct.pack_into("<I", head, 180, 16)
    head[312:320] = b".text\0\0\0"; struct.pack_into("<IIII", head, 320, size, 0x1000, size - 512 & ~511, 512); struct.pack_into("<I", head, 348, 0x60000020)
    return bytes(head) + os.urandom(16) + b"\xc3" * (size - 528)
open(top + "/model.txt", "w").write("""tree
version=v4
num_class=1
max_feature_idx=2567
objective=binary sigmoid:1

Tree=0
num_leaves=3
num_cat=0
split_feature=0 0
threshold=40000 60000
decision_type=2 2
left_child=-1 -2
right_child=1 -3
leaf_value=-9 3.6 12

end of trees
""")
env = dict(os.environ, BMC_GUARD_DIR=state, BMC_GUARD_RUN=run, BMC_GUARD_SOCKET=top + "/guard.sock", BMC_LOCK_SOCKET=top + "/lock.sock", BMC_GUARD_MODEL=top + "/model.txt", BMC_GUARD_FIREWALL="0")
log = open(top + "/log", "w")
# With systemd here, the service runs in the same box as in the image. That box once kept it from moving any file.
box = []
if os.path.isdir("/run/systemd/system"):
    unit = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../image/parts/guard/files/etc/systemd/system/bmcplus-guard.service")
    keep = ("NoNew", "Restrict", "Lock", "MemoryDeny", "SystemCall", "Capability", "UMask", "MemoryMax", "Limit")
    box = ["systemd-run", "--quiet", "--unit=bmc-guard-test", "--pipe", "--wait", "--collect"] + ["-p" + l.strip() for l in open(unit) if l.startswith(keep)] + ["-E" + k for k in env if k.startswith("BMC_")]
def start():
    p = subprocess.Popen(box + [guard, "serve"], env=env, stderr=log, stdout=log)
    assert until(lambda: os.path.exists(top + "/guard.sock") and ask({"do": "state"}))
    time.sleep(.5)
    return p
def stop(p):
    if box: subprocess.run(["systemctl", "stop", "bmc-guard-test"])
    else: p.terminate()
    p.wait()
def pid(p): return int(subprocess.run(["systemctl", "show", "-P", "MainPID", "bmc-guard-test"], capture_output=True, text=True).stdout) if box else p.pid
def ask(q):
    try:
        s = socket.socket(socket.AF_UNIX); s.settimeout(40); s.connect(top + "/guard.sock")
        s.sendall(json.dumps(q).encode() + b"\n")
        return json.loads(s.makefile().readline() or "null")
    except OSError: return None
def now(): return ask({"do": "state"})["state"]
def check(p): return as_founder([guard, "check", p], env=env)
pin = {"secret": "1234", "pin": True}

shutil.rmtree(play, ignore_errors=True)
service = start()
notes = []
def listen():
    s = socket.socket(socket.AF_UNIX); s.connect(top + "/guard.sock"); s.sendall(b'{"do":"watch"}\n')
    for l in s.makefile():
        l = json.loads(l)
        if "note" in l: notes.append(l["note"])
threading.Thread(target=listen, daemon=True).start()
try:
    fine, odd, bad, eicar = play + "/fine.exe", play + "/odd.exe", play + "/bad one.exe", play + "/test.com"
    write(fine, program(20000)); write(odd, program(50000)); write(bad, program(90000))
    write(eicar, b"X5O!P%@AP[4\\PZX54(P^)7CC)7}$" + b"EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*")
    says(until(lambda: not os.path.exists(bad) and not os.path.exists(eicar)), "a harmful program and the scanner test file are set aside by themselves")
    says(os.path.exists(fine) and os.path.exists(odd), "a harmless and an odd program stay")
    says(sorted(a["name"].removesuffix(".part") for a in now()["aside"]) == ["bad one.exe", "test.com"], "both are listed")
    says(until(lambda: len([n for n in notes if n["kind"] == "aside"]) == 2), "the desktop hears about both")
    r = check(fine); says(r.returncode == 0 and not r.stdout, "check: harmless may open")
    r = check(odd); says(r.returncode == 10 and "isn’t sure" in r.stdout, "check: odd is held back: " + r.stdout.strip())
    says([f["name"] for f in now()["found"]] == ["odd.exe"], "odd is reported")
    says("problem" in ask({"do": "allow", "sha": now()["found"][0]["sha"], "secret": "0000", "pin": True}) and "need" in ask({"do": "allow", "sha": now()["found"][0]["sha"]}), "allowing needs the right PIN")
    says(ask({"do": "allow", "sha": now()["found"][0]["sha"], **pin}).get("ok") and check(odd).returncode == 0, "allowed with the PIN, it opens")
    one = next(a for a in now()["aside"] if a["name"].startswith("bad one.exe"))
    says("need" in ask({"do": "put-back", "id": one["id"]}), "putting back needs the PIN")
    r = ask({"do": "put-back", "id": one["id"], **pin}); time.sleep(1)
    says(r.get("path") == one["path"] and os.stat(r["path"]).st_uid == who.pw_uid, "put back, it stays")
    says(as_founder(["ls", state + "/aside"]).returncode != 0, "the person's programs can't read what was set aside")

    space = home + "/.local/share/bmcplus/windows/guardtest/drive_c/bad.exe"
    write(space, program(80000))
    says(until(lambda: any(f["name"] == "bad.exe" for f in now()["found"])) and os.path.exists(space), "inside a Windows program's folder a guess is only reported")
    says(check(space).returncode == 10 and os.path.exists(space), "but it doesn't open")
    says(ask({"do": "set-aside", "sha": next(f["sha"] for f in now()["found"] if f["name"] == "bad.exe")}).get("ok") and not os.path.exists(space), "setting it aside by hand works")

    script = play + "/run.sh"
    write(script, b"#!/bin/sh\necho hi\n"); os.chmod(script, 0o755)
    t = time.time(); r = as_founder([script]); first = time.time() - t
    t = time.time(); as_founder([script]); again = time.time() - t
    says(r.stdout == "hi\n", f"a harmless script runs ({first*1000:.0f} ms, then {again*1000:.0f} ms)")
    # The list: make one that holds this very program.
    import hashlib, io, tarfile
    prog = play + "/tool"
    shutil.copy("/bin/echo", "/tmp/_echo"); data = open("/tmp/_echo", "rb").read() + os.urandom(8); os.remove("/tmp/_echo")
    t = io.BytesIO(); tar = tarfile.open(fileobj=t, mode="w:gz")
    text = f"{hashlib.sha256(data).hexdigest()}:{len(data)}:Unix.Trojan.Pretend-1:73\n".encode()
    i = tarfile.TarInfo("t.hsb"); i.size = len(text); tar.addfile(i, io.BytesIO(text)); tar.close()
    open(top + "/t.cvd", "wb").write(b"ClamAV-VDB:test".ljust(512) + t.getvalue())
    write(prog, data); os.chmod(prog, 0o755); time.sleep(.5)
    says(as_founder([prog, "x"]).stdout == "x\n", "a program that isn't on the list runs")
    subprocess.run([guard, "list", top + "/var/guard-list/list", top + "/t.cvd"], check=True, stdout=log)
    stop(service); os.remove(top + "/guard.sock")
    c = json.load(open(state + "/choices.json")); c["last_scan"] = int(time.time()); json.dump(c, open(state + "/choices.json", "w"))  # no full look now
    service = start()
    says(os.path.exists(prog), "it is still there"); r = as_founder(["sh", "-c", '"$0" x', prog])
    says(r.returncode in (126, 127) and not r.stdout and not os.path.exists(prog), f"({r.stderr.strip()}) once it is on the list the kernel refuses to start it, and it is set aside")
    says(now()["list"]["state"] == "ready", "the list shows as ready")

    # Scrambling files, as a program started from the dock would.
    docs = home + "/guardtest docs"
    os.makedirs(docs, exist_ok=True); os.chown(docs, who.pw_uid, who.pw_gid)
    code = "import os,sys,time\nfor i in range(40):\n open(sys.argv[1]+f'/photo{i}.jpg.locked','wb').write(os.urandom(20000)); time.sleep(.05)\n"
    p = subprocess.Popen(["python3", "-c", code, docs], user="founder", group="founder")
    says(until(lambda: now()["paused"]), "a program that scrambles files is paused")
    n = len(os.listdir(docs)); time.sleep(1)
    says(n == len(os.listdir(docs)) < 40, f"it stopped after {n} of 40 files")
    says("need" in ask({"do": "resume"}), "letting it go on needs the PIN")
    says(ask({"do": "end-paused"}).get("ok") and p.wait(5) == -9, "stopping it ends it")
    p = subprocess.run(["python3", "-c", "import os,sys\nfor i in range(40): open(sys.argv[1]+f'/p{i}.zip','wb').write(b'PK\\3\\4'+os.urandom(20000))", docs], user="founder", group="founder")
    says(p.returncode == 0 and not now()["paused"], "packing 40 zip files is left alone")

    # Thousands of small files, as an installer writes them.
    code = "import os,sys\nd=sys.argv[1]+'/many'; os.makedirs(d)\nfor i in range(3000): open(d+f'/{i}.dll','wb').write(b'MZ'+bytes(3000))"
    t = time.time(); subprocess.run(["python3", "-c", code, play], user="founder", group="founder", check=True); t = time.time() - t
    says(t < 3, f"3,000 small files are written in {t:.2f} s"); t = time.time()
    says(until(lambda: now()["waiting"] == 0, 60), f"and checked in the background within {time.time()-t:.0f} s")
    says(ask({"do": "scan", "value": True}).get("ok") and until(lambda: not now()["scan"], 60), "a full look through everything ends")

    says(ask({"do": "strict", "value": True}).get("ok") and "need" in ask({"do": "strict", "value": False}) and ask({"do": "strict", "value": False, **pin}).get("ok"), "blocking everything is quick, unblocking needs the PIN")
    says("need" in ask({"do": "defender", "value": False}) and ask({"do": "defender", "value": False, **pin}).get("ok"), "turning it off needs the PIN")
    write(bad + "2", program(90001)); time.sleep(1)
    says(os.path.exists(bad + "2"), "off means off")
    ask({"do": "defender", "value": True})
    s = socket.socket(socket.AF_UNIX); s.connect(top + "/guard.sock"); s.sendall(b"garbage\xff\n"); says("problem" in s.makefile().readline(), "nonsense gets a polite no")
    says(service.poll() is None, "the service is still running")
    r = int(next(l for l in open(f"/proc/{pid(service)}/status") if l.startswith("VmRSS")).split()[1]); says(r < 40000, f"it uses {r/1024:.0f} MB")
finally:
    stop(service)
    for d in (play, home + "/guardtest docs", home + "/.local/share/bmcplus/windows/guardtest"): shutil.rmtree(d, ignore_errors=True)
    print(open(top + "/log").read()[-3000:] if failed else ""); shutil.rmtree(top)
sys.exit(bool(failed))
