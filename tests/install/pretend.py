#!/usr/bin/env python3
"""A pretend /usr/lib/bmcplus/disk for looking at the installer's screens. Touches nothing.
   pretend.py SOCKET install|recovery|desk"""
import json, os, socketserver, sys, time
place, mode = sys.argv[1:3]
state = {"job": {}, "t": 0}
DISK = {"id": "x", "name": "Biwin 128", "size": 125069950976, "windows": True, "bmcos": False, "parts": [1, 2, 3, 4]}


def answer(q):
    d = q["do"]
    if d == "look":
        j = state["job"]
        if j.get("running"):
            p = (time.time() - state["t"]) * 12
            state["job"] = j = {"running": True, "step": "Copying bmcOS", "percent": min(99, p)} if p < 100 else {"done": True, "code": "7KQ2M-4XR9T-HV3WB-0DNEJ-C85GP", "version": "0.2.0"}
        return {"mode": mode, "job": j, "version": "0.2.0", "disks": [DISK], "current": "0.2.0", "previous": "0.1.1", "fell_back": True, "by_code": True}
    if d == "checks":
        return {"checks": [{"name": n, "state": s, "text": t} for n, s, t in (("Drive", "ok", "125 GB"), ("Memory", "ok", "4 GB"), ("Startup", "ok", "Secure Boot is on, and bmcOS works with it"), ("Wi-Fi", "ok", "Works"), ("Graphics", "ok", "Works"), ("Sound", "warn", "Not found"), ("Power", "ok", "Plugged in"))]}
    if d == "windows_usb": return {"kind": "", "sticks": 1}
    if d == "agree": return {"ticket": "t", "word": "ERASE"}
    if d in ("install", "update", "repair"): state.update(job={"running": True}, t=time.time()); return {}
    if d == "code": return {"code": "7KQ2M-4XR9T-HV3WB-0DNEJ-C85GP"}
    return {}


class T(socketserver.StreamRequestHandler):
    def handle(self):
        for line in self.rfile:
            q = json.loads(line); self.wfile.write(json.dumps({**answer(q), "n": q["n"]}).encode() + b"\n")


if os.path.exists(place): os.unlink(place)
socketserver.ThreadingUnixStreamServer(place, T).serve_forever()
