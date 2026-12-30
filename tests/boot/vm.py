#!/usr/bin/env python3
"""Starts a bmcOS image in a virtual laptop, drives it, takes pictures and checks the built-in drive.

  vm.py IMAGE OUT_DIR [--secure] [--size 1920x1080] [--memory 4096] [--files DIR] < commands

The image sits on a pretend 32 GB USB stick. The laptop also has a pretend built-in drive holding random data, whose
checksum must be the same afterwards. So must the part of the stick that the USB maker wrote; what bmcOS saves goes after it. The processor has no AVX, like the Gateway's.
Commands: wait S | shot NAME | click X Y [right] | move X Y | drag X Y X2 Y2 | scroll N | type TEXT | key [meta-]NAME | hold NAME S | until-change S
          | listen S (the system inside asks for pictures at 10.0.2.2:8765 with "shot NAME", "say WORDS" or "done")
          | plug MB (one more USB stick, empty) | words TEXT (anywhere: more words for the start line, such as modules_load=vivid for a pretend camera)
          | phone send|camera|end (a pretend phone: offers files, scans the square code on the screen and is the camera, leaves; see phone.py)
--files puts a folder on a second USB stick, called PROGRAMS, that is plugged in from the start.
Coordinates are screen pixels.
"""
import argparse, hashlib, json, os, pathlib, shutil, socket, subprocess, sys, time
import phone

ap = argparse.ArgumentParser()
ap.add_argument("image"); ap.add_argument("out")
ap.add_argument("--secure", action="store_true")
ap.add_argument("--size", default="1920x1080")
ap.add_argument("--memory", default="4096")
ap.add_argument("--inner", help="the built-in drive to use, kept as it is afterwards; not checked, because installing changes it")
ap.add_argument("--no-stick", action="store_true", help="start from the built-in drive, with nothing plugged in")
ap.add_argument("--second", default="", help="another USB stick to plug in, such as a Windows one")
ap.add_argument("--vars", help="the laptop's own memory of its start list, kept between starts")
ap.add_argument("--stick", help="the stick to use, kept as it is afterwards; made from the image if it isn't there yet")
ap.add_argument("--stick-size", type=int, default=32, help="in GB")
ap.add_argument("--files", default="")
ap.add_argument("--extra", default="", help="more words for the start line, for finding problems")
a = ap.parse_args()
W, H = map(int, a.size.split("x"))
out = pathlib.Path(a.out); out.mkdir(parents=True, exist_ok=True)
FW = pathlib.Path("/usr/share/OVMF")


def digest(p, start=0, end=None):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        f.seek(start)
        left = (end or os.path.getsize(p)) - start
        while left > 0 and (b := f.read(min(1 << 22, left))):
            h.update(b)
            left -= len(b)
    return h.hexdigest()


drive = pathlib.Path(a.inner) if a.inner else out / "laptop-drive.img"
if not drive.exists():
    # A Windows-like layout with random contents.
    with open(drive, "wb") as f:
        f.truncate(256 << 20)
    subprocess.run(["sfdisk", "-q", "--label", "gpt", drive], input="size=100M,type=U\nsize=16M\ntype=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7\n", text=True, check=True)
    subprocess.run(["mkfs.fat", "-F", "32", "--offset", "2048", drive, "102400"], check=True, stdout=subprocess.DEVNULL)
    with open(drive, "r+b") as f:
        f.seek(140 << 20); f.write(os.urandom(64 << 20))
todo = sys.stdin.readlines()
a.extra = " ".join([a.extra] + [l.strip()[6:] for l in todo if l.startswith("words ")]).strip()
if a.extra:
    copy = out / "copy.img"; shutil.copy(a.image, copy); a.image = str(copy)
    cfg = out / "grub.cfg"
    subprocess.run(["mcopy", "-n", "-o", "-i", f"{copy}@@1M", "::boot/grub/grub.cfg", cfg], check=True)
    cfg.write_text(cfg.read_text().replace(" noresume", " noresume " + a.extra))
    subprocess.run(["mcopy", "-o", "-i", f"{copy}@@1M", cfg, "::boot/grub/grub.cfg"], check=True)
programs_on = []
if a.files:
    programs = out / "programs.img"; programs.unlink(missing_ok=True)
    size = sum(f.stat().st_size for f in pathlib.Path(a.files).rglob("*") if f.is_file())
    with open(programs, "wb") as f:
        f.truncate(size + size // 20 + (256 << 20) & ~0xfffff)
    subprocess.run(["mkfs.fat", "-F", "32", "-n", "PROGRAMS", programs], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["mcopy", "-s", "-Q", "-i", programs, *pathlib.Path(a.files).iterdir(), "::"], check=True)
    programs_on = ["-drive", f"id=programs,if=none,format=raw,file={programs}", "-device", "usb-storage,bus=x.0,drive=programs,removable=on"]
stick = pathlib.Path(a.stick) if a.stick else out / "stick.img"
if not a.no_stick and not (a.stick and stick.exists()):
    subprocess.run(["cp", "--sparse=always", a.image, stick], check=True)
    with open(stick, "r+b") as f:
        f.truncate(a.stick_size * 1000 ** 3)
whole = [(p, 0, None) for p in ([] if a.inner else [drive]) + ([a.second] if a.second else [])]
before = {k: digest(*k) for k in whole + ([] if a.no_stick else [(stick, 1 << 20, os.path.getsize(a.image))])}

vars_ = pathlib.Path(a.vars) if a.vars else out / "vars.fd"
if not (a.vars and vars_.exists()):
    shutil.copy(FW / ("OVMF_VARS_4M.ms.fd" if a.secure else "OVMF_VARS_4M.fd"), vars_)
code = FW / ("OVMF_CODE_4M.secboot.fd" if a.secure else "OVMF_CODE_4M.fd")
sock = out / "qmp"; sock.unlink(missing_ok=True)
kvm = os.access("/dev/kvm", os.W_OK)
cmd = ["qemu-system-x86_64", "-machine", "q35" + (",smm=on" if a.secure else ""), "-m", a.memory, "-smp", "4",
       "-accel", "kvm" if kvm else "tcg,thread=multi,tb-size=1024",
       "-cpu", "host,-avx,-avx2,-avx512f" if kvm else "Nehalem,+aes,+sha-ni,+rdrand,+movbe,+pclmulqdq",
       "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={code}", "-drive", f"if=pflash,format=raw,unit=1,file={vars_}",
       "-device", "qemu-xhci,id=x", *([] if a.no_stick else ["-drive", f"id=stick,if=none,format=raw,file={stick}", "-device", "usb-storage,bus=x.0,drive=stick,bootindex=0,removable=on"]),
       *(["-drive", f"id=second,if=none,format=raw,file={a.second}", "-device", "usb-storage,bus=x.0,drive=second,removable=on"] if a.second else []),
       "-drive", f"id=inner,if=none,format=raw,file={drive}", "-device", "nvme,drive=inner,serial=laptop,bootindex=1",
       "-device", "usb-tablet,bus=x.0", "-device", "usb-kbd,bus=x.0",
       "-vga", "none", "-device", f"virtio-vga,xres={W},yres={H}", "-display", "none",
       "-audiodev", "none,id=n", "-device", "intel-hda", "-device", "hda-duplex,audiodev=n",
       "-nic", "user,model=virtio-net-pci" + ("," + phone.PORTS if any(l.startswith("phone ") for l in todo) else ""), "-qmp", f"unix:{sock},server,nowait", "-serial", f"file:{out / 'serial.txt'}", *programs_on]
if a.secure:
    cmd += ["-global", "driver=cfi.pflash01,property=secure,value=on"]
vm = subprocess.Popen(cmd)
for _ in range(100):
    if sock.exists():
        break
    time.sleep(.1)
s = socket.socket(socket.AF_UNIX); s.connect(str(sock)); io = s.makefile("rw")
io.readline()


def do(name, **args):
    io.write(json.dumps({"execute": name, "arguments": args}) + "\n"); io.flush()
    while True:
        r = json.loads(io.readline())
        if "return" in r:
            return r["return"]
        if "error" in r:
            print("machine said:", r["error"]["desc"], file=sys.stderr); return None


do("qmp_capabilities")
start = time.time()


def shot(name):
    p = out / f"{name}.ppm"
    do("screendump", filename=str(p))
    from PIL import Image
    im = Image.open(p).convert("RGB"); im.save(out / f"{name}.png"); p.unlink()
    print(f"{time.time() - start:6.1f}s  picture {name} {im.size}", flush=True)
    return im


def move(x, y):
    do("input-send-event", events=[{"type": "abs", "data": {"axis": "x", "value": int(x * 32767 / W)}}, {"type": "abs", "data": {"axis": "y", "value": int(y * 32767 / H)}}])
    time.sleep(.06)


def button(b, down):
    do("input-send-event", events=[{"type": "btn", "data": {"button": b, "down": down}}]); time.sleep(.12)


NAMES = {" ": "spc", ".": "dot", "-": "minus", "/": "slash", "\n": "ret", ",": "comma", "=": "equal", ";": "semicolon", "'": "apostrophe"}
SHIFTED = {"@": "2", "{": "bracket_left", "}": "bracket_right", ":": "semicolon", "_": "minus", "+": "equal", "!": "1", "|": "backslash", ">": "dot", "<": "comma", "*": "8", "&": "7", "$": "4", "(": "9", ")": "0", '"': "apostrophe", "~": "grave_accent", "#": "3", "%": "5", "?": "slash"}


def keys(names, hold=80):
    do("send-key", keys=[{"type": "qcode", "data": n} for n in names], **{"hold-time": hold}); time.sleep(hold / 1000 + .08)


def listen(seconds):
    """Does what the system inside asks for, until it says done or falls silent for too long."""
    door = socket.create_server(("127.0.0.1", 8765)); end = time.time() + seconds
    try:
        while time.time() < end:
            door.settimeout(max(1, end - time.time()))
            line, _ = door.accept()
            with line, line.makefile("rw") as f:
                line.settimeout(10); words = f.readline().strip()
                kind, _, rest = words.partition(" ")
                if kind == "shot": shot("".join(ch if ch.isalnum() or ch in "-_" else "-" for ch in rest)[:60])
                elif kind == "say":
                    print(rest, flush=True)
                    with open(out / "said.txt", "a") as said: said.write(rest + "\n")
                f.write("ok\n"); f.flush()
                if kind == "done": return
    except TimeoutError:
        print("nothing more was heard", flush=True)
    finally:
        door.close()


pretend = phone.Phone(out)
for line in todo:
    w = line.split()
    if not w or w[0].startswith("#"):
        continue
    if vm.poll() is not None:
        print("the machine turned off"); break
    c = w[0]
    if c == "wait": time.sleep(float(w[1]))
    elif c == "shot": shot(w[1])
    elif c == "move": move(int(w[1]), int(w[2]))
    elif c == "click":
        move(int(w[1]), int(w[2])); b = "right" if len(w) > 3 else "left"; button(b, True); button(b, False)
    elif c == "scroll":
        for _ in range(abs(int(w[1]))): button("wheel-down" if int(w[1]) > 0 else "wheel-up", True); button("wheel-down" if int(w[1]) > 0 else "wheel-up", False)
    elif c == "drag":
        x, y, X, Y = map(int, w[1:5]); move(x, y); button("left", True)
        for i in range(1, 11): move(x + (X - x) * i / 10, y + (Y - y) * i / 10)
        button("left", False)
    elif c == "type":
        for ch in line.rstrip("\n")[5:]:
            if ch in SHIFTED: keys(["shift", SHIFTED[ch]])
            elif ch.isupper(): keys(["shift", ch.lower()])
            else: keys([NAMES.get(ch, ch)])
    elif c == "key": keys(["meta_l" if k == "meta" else k for k in w[1].split("-")])
    elif c == "hold": keys(["meta_l" if k == "meta" else k for k in w[1].split("-")], int(float(w[2]) * 1000))
    elif c == "still":  # still SECONDS LIMIT: until the picture has not changed for that long
        last, since, end = None, time.time(), time.time() + float(w[2])
        while time.time() < end and time.time() - since < float(w[1]):
            p = out / "f.ppm"; do("screendump", filename=str(p)); d = hashlib.md5(p.read_bytes()).digest()
            if d != last: last, since = d, time.time()
            time.sleep(.5)
        print(f"{time.time() - start:6.1f}s  still", flush=True)
    elif c == "phone": pretend.do(w[1], shot)
    elif c == "listen": listen(float(w[1]))
    elif c == "plug":
        extra = out / "plugged-stick.img"; extra.write_bytes(b""); os.truncate(extra, int(w[1]) << 20)
        do("blockdev-add", **{"node-name": "plugged", "driver": "raw", "file": {"driver": "file", "filename": str(extra)}})
        do("device_add", driver="usb-storage", bus="x.0", drive="plugged", removable=True, id="plugged")
    elif c == "film":   # film NAME SECONDS EVERY: pictures only when something changed
        last = None; end = time.time() + float(w[2]); n = 0
        while time.time() < end:
            t = time.time(); p = out / "f.ppm"; do("screendump", filename=str(p)); d = p.read_bytes()
            if d != last:
                from PIL import Image
                Image.open(p).convert("RGB").resize((W // 3, H // 3)).save(out / f"{w[1]}-{int(t - start):03d}-{n:03d}.jpg"); n += 1; last = d
            time.sleep(max(0, float(w[3]) - (time.time() - t)))
        print(f"filmed {n} changes")
if vm.poll() is None:
    do("quit")
vm.wait(20)
ok = True
for k, h in before.items():
    same = digest(*k) == h; ok &= same
    print(("unchanged: " if same else "CHANGED: ") + str(k[0]) + ("" if k[2] is None else ", the part the USB maker wrote"))
sys.exit(0 if ok else 1)
