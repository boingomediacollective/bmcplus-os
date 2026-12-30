#!/usr/bin/env python3
"""Files with a pretend shared drive: links this laptop to a pretend home PC, with Malakai already on it.
   OUT=/work shared.py WIDTH HEIGHT < commands     CODE in the commands becomes a fresh link code."""
import os, pathlib, subprocess, sys, tempfile, threading, time
HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent.parent / "drive/tests"))
from rig import Rig, BIN

with Rig() as r:
    other = r.laptop("Malakai’s laptop", "Malakai", "h.malakai.s")
    for d in ("Film/Rushes", "Music", "Scripts"): (other.shared / d).mkdir(parents=True)
    (other.shared / "Scripts/Episode 4.txt").write_text("INT. STUDIO\n")
    (other.shared / "Shot list.txt").write_text("1. Wide\n")
    (other.shared / "Old notes.txt").write_text("x"); other.ask(do="delete", path="Old notes.txt")
    code = r.code("Sam", lasting=True)
    commands = sys.stdin.read().replace("CODE", code)
    if "PCOFF" in commands: threading.Thread(target=lambda: (time.sleep(float(os.environ["PC_OFF_AFTER"])), r.stop_pc()), daemon=True).start()
    env = {**r.env, "BEFORE": str(BIN / "bmc-drive")}
    subprocess.run([HERE / "session.sh", *sys.argv[1:3], "1"], input=commands.replace("PCOFF", ""), text=True, env=env)
