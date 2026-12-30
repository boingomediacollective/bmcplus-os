#!/usr/bin/env python3
"""Real crashes on a virtual laptop: the real service, its unit and its settings, on Ubuntu's kernel and systemd.

  vm.py WORK        needs root, docker, qemu, e2fsprogs. Takes a few minutes the first time, one or two after that.

A program crashes, memory runs out, a bmcOS service fails, and the power goes. BMC+ is a pretend one on this computer.
"""
import http.server, json, os, pathlib, re, shutil, subprocess, sys, threading, time

ROOT = pathlib.Path(__file__).resolve().parents[2]
work = pathlib.Path(sys.argv[1]).resolve()
work.mkdir(parents=True, exist_ok=True)
SECRET = "my-secret-film"

DOCKER = """FROM ubuntu:26.04 AS system
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq && mkdir -p /etc/initramfs-tools/conf.d && printf 'MODULES=most\\nCOMPRESS=zstd\\nRESUME=none\\n' > /etc/initramfs-tools/conf.d/try && \\
    apt-get install -y -qq --no-install-recommends linux-image-generic initramfs-tools zstd python3 systemd systemd-sysv udev dbus libpam-systemd systemd-resolved iproute2 gcc libc6-dev $(grep -v '^#' PACKAGES) >/tmp/a.log 2>&1 || (tail -30 /tmp/a.log; false)
COPY etc/ /etc/
COPY parts/ /
COPY try/ /
RUN useradd -m -u 1000 founder; printf 'VERSION_ID="0.2.0"\\n' > /etc/os-release; echo 'int inner(int *p) { return *p; } int main(void) { return inner((int *)8); }' | gcc -O0 -rdynamic -xc -o /usr/bin/crasher -; \\
    systemctl enable bmcplus-health.service try.service systemd-networkd.service; systemctl mask getty@.service serial-getty@.service getty.target systemd-networkd-wait-online.service; \\
    systemctl set-default graphical.target; K=$(ls /lib/modules); update-initramfs -c -k "$K" && cp /boot/vmlinuz-"$K" /vmlinuz && cp /boot/initrd.img-"$K" /initrd.img
FROM ubuntu:26.04 AS disk
COPY --from=system / /tree
RUN rm -f /tree/.dockerenv && mkfs.ext4 -q -d /tree /disk.img 3G && mv /tree/vmlinuz /tree/initrd.img / && rm -rf /tree
"""
TRY = f"""#!/usr/bin/python3
import json, os, pathlib, resource, socket, subprocess, time
out = open("/dev/ttyS1", "w", buffering=1)
def ask(q):
    s = socket.socket(socket.AF_UNIX); s.connect("/run/bmcplus/health.sock"); s.sendall(json.dumps(q).encode() + b"\\n"); return json.loads(s.makefile().readline())
def until(what):
    for _ in range(40):
        ask({{"do": "send"}}); time.sleep(2)
        if what(ask({{"do": "now"}})): return
print("START", json.dumps(ask({{"do": "now"}})), file=out)
if "second" in open("/proc/cmdline").read():
    until(lambda a: a["facts"])
    print("SECOND", json.dumps(ask({{"do": "now"}})), file=out)
    subprocess.run(["systemctl", "poweroff"]); raise SystemExit
print("PATTERN", open("/proc/sys/kernel/core_pattern").read().strip(), file=out)
subprocess.run(["systemd-run", "-q", "--wait", "--uid=1000", "-p", "LimitCORE=infinity", "/usr/bin/crasher", "/home/founder/{SECRET}.txt"])
subprocess.run(["systemctl", "start", "bmcplus-fails.service"])
subprocess.run(["systemd-run", "-q", "--wait", "--uid=1000", "-p", "OOMScoreAdjust=1000", "/usr/bin/python3", "-c", "x = []\\nwhile True: x.append(bytearray(1 << 24))"])
until(lambda a: len(a["reports"]) >= 3)
print("DONE", json.dumps(ask({{"do": "now"}})), file=out)
print("KEPT", [str(p) for p in pathlib.Path("/var/lib/systemd/coredump").rglob("*")], file=out)
print("COST", subprocess.run(["systemctl", "show", "bmcplus-health", "-p", "MemoryCurrent,CPUUsageNSec,NRestarts"], capture_output=True, text=True).stdout.replace("\\n", " "), file=out)
time.sleep(1000)
"""


def build():
    ctx = work / "ctx"
    shutil.rmtree(ctx, ignore_errors=True)
    part = ROOT / "image/parts/health"
    shutil.copytree(part / "files", ctx / "parts")
    (ctx / "parts/usr/lib/bmcplus").mkdir(parents=True, exist_ok=True)
    shutil.copy(ROOT / "image/parts/lost/files/usr/lib/bmcplus/lost", ctx / "parts/usr/lib/bmcplus/lost")
    (ctx / "etc").mkdir()
    shutil.copytree(ROOT / "image/files/etc/systemd/journald.conf.d", ctx / "etc/systemd/journald.conf.d")
    for path, words in {
        "usr/lib/try": TRY,
        "usr/lib/bmcplus/fails": f"#!/usr/bin/python3 -I\nimport subprocess\ndef deep():\n    open('/home/founder/{SECRET}.txt')\ndeep()\n",
        "etc/systemd/system/bmcplus-fails.service": "[Service]\nExecStart=/usr/lib/bmcplus/fails\nType=oneshot\n",
        "etc/systemd/system/try.service": "[Unit]\nAfter=bmcplus-health.service\n[Service]\nExecStart=/usr/lib/try\nOOMPolicy=continue\n[Install]\nWantedBy=graphical.target\n",
        "etc/tmpfiles.d/try.conf": "d /run/bmcplus 0755\n",
        "etc/fstab": "/dev/vda / ext4 rw 0 1\n",
        # The same program, asking the pretend BMC+.
        "usr/lib/health-try": "#!/usr/bin/python3 -I\nimport importlib.machinery, importlib.util\nl = importlib.machinery.SourceFileLoader('health', '/usr/lib/bmcplus/health'); m = importlib.util.module_from_spec(importlib.util.spec_from_loader('health', l)); l.exec_module(m)\n"
                              "import functools\nm.Health = functools.partial(m.Health, api='http://' + [w for w in open('/proc/cmdline').read().split() if w.startswith('site=')][0][5:]); m.main()\n",
        "etc/systemd/system/bmcplus-health.service.d/try.conf": "[Service]\nExecStart=\nExecStart=/usr/lib/health-try\n",
        "var/lib/bmcplus/lost/me.json": '{"id": "11111111-1111-4111-8111-111111111111", "key": "secret"}',
        "etc/systemd/network/a.network": "[Match]\nName=en*\n[Network]\nDHCP=ipv4\n"}.items():
        p = ctx / "try" / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(words)
        p.chmod(0o755 if path.startswith("usr/lib") else 0o644)
    packages = " ".join(l for l in (part / "packages.txt").read_text().splitlines() if not l.startswith("#"))
    text = DOCKER.replace("$(grep -v '^#' PACKAGES)", packages)
    if ca := os.environ.get("CA"):          # a computer behind a proxy brings its own certificates
        shutil.copy(ca, ctx / "ca.crt")
        text = text.replace("ENV DEB", 'COPY ca.crt /etc/ssl/certs/ca-certificates.crt\nRUN sed -i "s#http://#https://#g" /etc/apt/sources.list.d/*.sources\nENV DEB', 1)
    (ctx / "Dockerfile").write_text(text)
    subprocess.run(["docker", "build", "-q", "--network", "host", "-t", "bmc-health-try", str(ctx)], check=True, stdout=subprocess.DEVNULL)
    c = subprocess.run(["docker", "create", "bmc-health-try", "true"], check=True, capture_output=True, text=True).stdout.strip()
    for f in ("vmlinuz", "initrd.img", "disk.img"):
        subprocess.run(["docker", "cp", "-q", f"{c}:/{f}", str(work / f)], check=True)
    subprocess.run(["docker", "rm", c], check=True, stdout=subprocess.DEVNULL)


heard = []


class Site(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        heard.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
        self.send_response(200); self.end_headers(); self.wfile.write(b'{"known": true}')

    def log_message(self, *_): pass


def start(port, more=""):
    said, console = work / "said.txt", work / "console.txt"
    said.write_text("")
    accel = "kvm" if os.access("/dev/kvm", os.W_OK) else "tcg,thread=multi,tb-size=512"
    vm = subprocess.Popen(["qemu-system-x86_64", "-machine", "q35", "-accel", accel, "-cpu", "max", "-smp", "2", "-m", "1024", "-display", "none", "-no-reboot", "-kernel", work / "vmlinuz", "-initrd", work / "initrd.img",
        "-append", f"root=/dev/vda rw console=ttyS0 panic=5 site=10.0.2.2:{port} loglevel=4 {more}", "-drive", f"if=virtio,format=raw,file={work / 'disk.img'},cache=unsafe",
        "-nic", "user,model=virtio-net-pci", "-serial", f"file:{console}", "-serial", f"file:{said}"])

    def wait(word, seconds=300):
        end = time.time() + seconds
        while time.time() < end:
            if m := re.search(rf"^{word} (.*)$", said.read_text(), re.M):
                return m[1]
            time.sleep(.5)
        vm.kill()
        raise SystemExit(f"never said {word}\n{said.read_text()}\n{console.read_text(errors='replace')[-3000:]}")
    return vm, wait


build()
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=server.serve_forever, daemon=True).start()
vm, wait = start(server.server_port)
print("pattern:", wait("PATTERN"))
done = json.loads(wait("DONE"))
kept, cost = wait("KEPT"), wait("COST")
vm.kill(); vm.wait()                                # the power goes
for r in done["reports"]:
    print(json.dumps(r))
print("facts:", done["facts"], "\nkept:", kept, "\ncost:", cost)
by = {r["kind"]: r for r in done["reports"]}
assert by["program"]["program"] == "crasher" and by["program"]["what"] == "SIGSEGV" and "inner (crasher)" in by["program"]["trace"], by
assert by["service"]["program"] == "bmcplus-fails" and by["service"]["what"] == "FileNotFoundError" and "deep (fails:4)" in by["service"]["trace"], by
assert by["memory"]["program"].startswith("python3"), by
assert len(done["reports"]) == 3, "one report for each"
assert "stop" not in by and kept == "[]"
assert SECRET not in json.dumps(heard) + json.dumps(done)
sent = {c["kind"] for h in heard for c in h["crashes"]}
assert {"program", "service", "memory"} <= sent, sent

vm, wait = start(server.server_port, "second")      # after the power went, and then a normal shutdown
assert [r["kind"] for r in json.loads(wait("SECOND"))["reports"]].count("stop") == 1
vm.wait(120)
vm, wait = start(server.server_port, "second")
assert next(r for r in json.loads(wait("SECOND"))["reports"] if r["kind"] == "stop")["times"] == 1
vm.wait(120)
print("all good")
