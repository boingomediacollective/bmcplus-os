#!/usr/bin/env python3
"""A call over a made-up bad network, to see what is left of it. Needs root and /dev/net/tun.
   rough.py [delay=MS] [shake=MS] [loss=PERCENT] [rate=KBIT] [seconds=N] [screen] [relax=SECONDS: the network turns good after this]"""
import fcntl, heapq, os, random, select, struct, subprocess, sys, tempfile, threading, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rig import Laptop, link, talk

o = dict(delay=20, shake=0, loss=0, rate=0, seconds=25, relax=0); o.update({k: float(v) for k, _, v in (a.partition("=") for a in sys.argv[1:]) if v})
run = lambda c: subprocess.run(c, shell=True, check=True)
tag = os.getpid() % 10000


def tun(ns, addr):
    f = os.open("/dev/net/tun", os.O_RDWR); name = f"r{ns[-1]}{tag}"
    fcntl.ioctl(f, 0x400454ca, struct.pack("16sH", name.encode(), 0x1001))
    run(f"ip netns add {ns}; ip link set {name} netns {ns}; ip -n {ns} addr add {addr}/24 dev {name}; ip -n {ns} link set lo up; ip -n {ns} link set {name} up; ip -n {ns} route add default dev {name}")
    return f


def carry(fds):
    line, n, free = [], 0, [0, 0]
    while True:
        wait = max(0, line[0][0] - time.time()) if line else 1
        for f in select.select(fds, [], [], wait)[0]:
            p, i, now = os.read(f, 2000), fds.index(f), time.time()
            if o["loss"] and random.random() * 100 < o["loss"]: continue
            at = now
            if o["rate"]:
                if free[i] - now > .25: continue   # the router's queue is full
                free[i] = at = max(now, free[i]) + len(p) * 8 / o["rate"] / 1000
            n += 1; heapq.heappush(line, (at + (o["delay"] + random.random() * o["shake"]) / 1000, n, fds[1 - i], p))
        while line and line[0][0] <= time.time():
            _, _, to, p = heapq.heappop(line)
            try: os.write(to, p)
            except OSError: pass


names = [f"rough{tag}{c}" for c in "ab"]
try:
    fds = [tun(names[0], "10.9.0.1"), tun(names[1], "10.9.0.2")]
    threading.Thread(target=carry, args=(fds,), daemon=True).start()
    d = tempfile.mkdtemp()
    a, b = (Laptop(d, who, ["ip", "netns", "exec", ns], BMC_TALK_HOST=ip) for who, ns, ip in zip(("Sam", "Alex"), names, ("10.9.0.1", "10.9.0.2")))
    link(a, b); talk(a, b, video=True)
    if "screen" in sys.argv: a.do("screen", node=0, width=1920, height=1080, whole=True)
    work = lambda l: sum(map(int, open(f"/proc/{l.p.pid}/stat").read().rsplit(")", 1)[1].split()[11:13]))
    was, busy, t = dict(b.frames), work(a), time.time(); began = t
    while time.time() - began < o["seconds"]:
        time.sleep(4); a.do("told"); time.sleep(.1); now, dt = dict(b.frames), time.time() - t
        print({k: round((now[k] - was.get(k, 0)) / dt) for k in now if k != "me"}, "sound %.2f" % b.level.get(False, 0), "cpu %d%%" % ((work(a) - busy) / dt), a.heard("told")[-1], "poor" if b.call and b.call["poor"] else "", "LOST" if not b.call or b.call["lost"] else "", flush=True)
        was, busy, t = now, work(a), time.time()
        if o["relax"] and t - began > o["relax"]: o.update(loss=0, rate=0, shake=0, relax=0); print("network is good now")
    a.stop(); b.stop()
finally:
    for n in names: subprocess.run(["ip", "netns", "del", n], stderr=subprocess.DEVNULL)
