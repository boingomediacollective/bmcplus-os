"""The home PC for a test over the real internet: BMC+ Share as it ships, its worker in the sandbox, a pretend BMC+
and a pretend external drive X:. Puts the link code where the laptop's job can find it.   pc.py EXE"""
import http.server, json, os, pathlib, subprocess, sys, threading, time
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
from rig import Bmc, wait
sys.stdout = sys.stderr = out = open("pc.txt", "w", buffering=1, encoding="utf-8")   # outlives the step that started this
GH = ["gh", "api", f"repos/{os.environ['GITHUB_REPOSITORY']}/actions/runs/{os.environ['GITHUB_RUN_ID']}/artifacts?per_page=100", "-q", ".artifacts[].name"]

api = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Bmc); threading.Thread(target=api.serve_forever, daemon=True).start()
home = pathlib.Path(os.environ["RUNNER_TEMP"]) / "share"
p = subprocess.Popen([sys.argv[1], "--headless", home], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=out, encoding="utf-8",
                     env={**os.environ, "BMC_API": f"http://127.0.0.1:{api.server_port}", "BMC_DRIVE_LOG": "info,bmc_drive_core=debug"})
now = {}
def hear():
    for l in p.stdout:
        was = now.get("state"), now.get("people"); now.update(json.loads(l))
        if (now["state"], now["people"]) != was: print(time.strftime("%X"), now["state"], now["people"], now["problem"], flush=True)
threading.Thread(target=hear, daemon=True).start()
def click(do, **o): p.stdin.write(json.dumps({"do": do, **o}) + "\n"); p.stdin.flush()

wait(lambda: now); print([d["path"] for d in now["drives"]], flush=True)
click("share", drive="X:\\"); wait(lambda: now["state"] == "on", 40)
# The sandbox can't reach this computer itself, which is where the pretend BMC+ is.
subprocess.run(["CheckNetIsolation", "LoopbackExempt", "-a", "-n=BMCPlus.Share.Worker"], check=True, stdout=out)
click("code", person="Sam", lasting=False); wait(lambda: now["code"], 20)
pathlib.Path("code.txt").write_text(now["code"]["code"])
print("::notice::code ready", flush=True)
files = pathlib.Path("X:/BMC+ Shared/Files")
end = time.time() + 600
while time.time() < end and "laptop-done" not in subprocess.run(GH, capture_output=True, text=True).stdout.split():
    time.sleep(6)
found = sorted(str(f.relative_to(files)) for f in files.rglob("*") if f.is_file()); print(found)
assert (files / "hello/from the laptop.txt").read_text() == "over the internet"
assert now["people"] == ["Sam"], now["people"]
# Pulled out without a word, and back in.
n = subprocess.run(["pwsh", "-c", "(Get-Partition -DriveLetter X).DiskNumber"], capture_output=True, text=True, check=True).stdout.strip()
def disk(gone): subprocess.run(["pwsh", "-c", f"Set-Disk -Number {n} -IsOffline ${gone}"], check=True, stdout=out, stderr=out); time.sleep(3); print("gone:", gone, os.path.exists("X:/"), now["state"])
disk(True); wait(lambda: now["state"] == "unplugged", 30); print("noticed that the drive was pulled out")
disk(False); wait(lambda: now["state"] == "on", 60); print("and that it came back")
click("quit"); p.wait(20)
