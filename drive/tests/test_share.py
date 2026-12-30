"""BMC+ Share itself: what its window does, with folders standing in for drives."""
import json, os, shutil, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(__file__))
from rig import BIN, Laptop, Rig, wait


class Share:
    def __init__(self, r):
        self.disks = r.dir / "disks"; self.at = r.dir / "settings"; self.v = None
        for d in "EFG": (self.disks / d).mkdir(parents=True, exist_ok=True)
        self.env = {**r.env, "BMC_DISKS": str(self.disks), "BMC_API": f"http://127.0.0.1:{r.api.server_port}"}
        self.start()
    def start(self):
        self.p = subprocess.Popen([BIN / "bmc-share", "--headless", self.at], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=self.env)
        threading.Thread(target=lambda p: [setattr(self, "v", json.loads(l)) for l in p.stdout], args=(self.p,), daemon=True).start()
        wait(lambda: self.v)
    def click(self, do, **o): self.p.stdin.write(json.dumps({"do": do, **o}) + "\n"); self.p.stdin.flush()
    def quit(self): self.click("quit"); self.p.wait(10); self.v = None
    def state(self, s, t=30): wait(lambda: self.v["state"] == s, t)


def test_a_day_with_bmc_share():
    with Rig(pc=False) as r:
        s = Share(r); E, F, G = (str(s.disks / d) for d in "EFG")
        try:
            assert s.v["state"] == "new" and [d["name"] for d in s.v["drives"]] == ["E", "F", "G"]
            s.click("share", drive="/etc"); wait(lambda: s.v["problem"]); assert s.v["state"] == "new"
            s.click("share", drive=E); s.state("on"); assert not s.v["problem"]
            s.click("backup", drive=E); wait(lambda: "itself" in (s.v["problem"] or ""))
            s.click("backup", drive=F); wait(lambda: s.v["backup"] and s.v["backup"]["state"] == "done", 30); s.state("on")
            s.click("code", person="  ", lasting=False); wait(lambda: s.v["problem"])
            s.click("code", person="Sam", lasting=False); wait(lambda: s.v["code"]); time.sleep(1.5)
            l = Laptop(r, "sams", "h.sam.s"); assert "ok" in l.ask(do="link", code=s.v["code"]["code"], laptop="Sam’s laptop"); l.wait_state("on")
            wait(lambda: s.v["people"] == ["Sam"] and s.v["code"] is None)
            assert [(x["laptop"], x["person"]) for x in s.v["laptops"]] == [("Sam’s laptop", "Sam")]
            (l.shared / "a.txt").write_text("a"); wait(lambda: (s.disks / "F/BMC+ Backup/Files/a.txt").exists(), 20)
            # Safely remove, and back under another letter.
            s.click("pause", on=True); s.state("paused"); l.wait_state("off"); assert s.v["people"] == []
            (s.disks / "E").rename(s.disks / "Q"); s.click("pause", on=False)
            wait(lambda: s.v["state"] == "on" and s.v["drive"]["name"] == "Q", 30); l.wait_state("on", 40); wait(lambda: (l.shared / "a.txt").exists()); assert (l.shared / "a.txt").read_text() == "a"; assert s.v["drive"]["name"] == "Q"
            # Closing and opening remembers everything; so does the worker crashing.
            s.quit(); l.wait_state("off", 40); s.start(); s.state("on"); l.wait_state("on", 40)
            subprocess.run(["pkill", "-P", str(s.p.pid)]); time.sleep(.5); s.state("on"); l.wait_state("on", 40)
            # The drive breaks: a new one is filled from the backup, and the laptop just goes on.
            shutil.move(s.disks / "Q", r.dir / "broken"); s.state("unplugged"); l.wait_state("unplugged")
            s.click("share_from_backup", drive=G, backup=F); s.state("on", 40); l.wait_state("on", 40)
            wait(lambda: (l.shared / "a.txt").exists()); assert l.status["lost"] == 0
            s.click("unlink", id=s.v["laptops"][0]["id"]); l.wait_state("unlinked"); wait(lambda: s.v["laptops"] == [])
        finally:
            s.p.kill()
