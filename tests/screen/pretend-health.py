"""The real health service on a made-up laptop with a few crashes, for looking at the page in Settings.  pretend-health.py FOLDER"""
import importlib.machinery, importlib.util, os, pathlib, sys, time
PARTS = pathlib.Path(__file__).resolve().parents[2] / "image/parts"
os.environ["BMC_LOST_FILE"] = str(PARTS / "lost/files/usr/lib/bmcplus/lost")
loader = importlib.machinery.SourceFileLoader("health", str(PARTS / "health/files/usr/lib/bmcplus/health"))
health = importlib.util.module_from_spec(importlib.util.spec_from_loader("health", loader))
loader.exec_module(health)
at = pathlib.Path(sys.argv[1])
h = health.Health(at / "home", at, "http://127.0.0.1:1", "0.2.0", tool=lambda *_, **__: "", boot="one", me=at / "nobody")
h.facts = dict(battery=dict(percent=64, health=93, charging=True), drive=dict(kind="mmc", used=int(os.environ.get("WORN", 10))), space=dict(total=118e9, free=71e9),
               memory=dict(total=3.9e9, free=1.4e9, waits=0), heat=dict(now=51, top=78), safe=dict(firewall=True, defender=True))
for ago, kind, program, what, trace in ((90000, "stop", "", "", ""), (7200, "program", "bmc-shell", "SIGSEGV", "libQt6Core.so.6 + 0x2a1b7c\nFiles::open (bmc-shell)")):
    h.add(dict(id=kind.ljust(32, "0"), kind=kind, program=program, what=what, trace=trace, version="0.2.0", at=int(time.time()) - ago))
with health.lost.Server(str(at / "health.sock"), health.lost.Talk) as s:
    s.lost = h
    s.serve_forever()
