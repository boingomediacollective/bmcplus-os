"""The laptop's side of that test, on another computer: the real bmc-drive with a real ~/Shared."""
import hashlib, os, pathlib, sys, tempfile, time
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
from rig import Laptop, wait

class R: pass
r = R(); r.dir = pathlib.Path(tempfile.mkdtemp()); r.laptops = []
r.env = {**os.environ, "BMC_DRIVE_NET": "", "BMC_DRIVE_LOG": "warn,bmc_drive_core=info"}
l = Laptop(r, "laptop", "h.sam.s")
try:
    t = time.time()
    for k in range(4):
        a = l.ask(do="link", code=sys.argv[1], laptop="Sam’s laptop"); print("link", {k: v for k, v in a.items() if k == "no"} or "ok", round(time.time() - t, 1), "s", flush=True)
        if "ok" in a: break
        time.sleep(5)
    l.wait_state("on", 60); print("on after", round(time.time() - t, 1), "s; straight to the PC:", l.status["direct"], flush=True)
    s = l.shared
    (s / "hello").mkdir(); (s / "hello/from the laptop.txt").write_text("over the internet")
    for bad in ("../../Private/secret.txt", "..\\..\\Private\\secret.txt", "C:\\Windows\\win.ini", "hello/..\\..\\System\\drive.json"):
        assert not (s / bad.replace("/", "\u2215") if "/" in bad else s / bad).exists()
    b = os.urandom(40 << 20); t = time.time(); (s / "big.bin").write_bytes(b); up = time.time() - t
    t = time.time(); got = hashlib.sha256((s / "big.bin").read_bytes()).digest(); down = time.time() - t
    assert got == hashlib.sha256(b).digest()
    time.sleep(3); wait(lambda: l.status)
    print(f"40 MB up {up:.1f} s, down {down:.1f} s; straight to the PC: {l.status['direct']}")
    (s / "big.bin").unlink(); (s / "hello/from the laptop.txt").rename(s / "hello/x.txt"); (s / "hello/x.txt").rename(s / "hello/from the laptop.txt")
    assert sorted(os.listdir(s)) == ["a.txt", "hello"], os.listdir(s)   # a.txt was there before
    t = l.ask(do="trash"); assert [x["name"] for x in t["ok"]] == ["big.bin"], t
    pathlib.Path("done.txt").write_text("done"); print("::notice::laptop done", flush=True)
    if os.fork() == 0:   # stay on until the PC has looked
        os.setsid(); time.sleep(90); l.stop(); os._exit(0)
    os._exit(0)
except BaseException:
    print((r.dir / "laptop.log").read_text()[-5000:]); l.stop(); raise
