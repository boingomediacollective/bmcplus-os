#!/usr/bin/env python3
"""Two computers that share nothing but the internet: far.py one | far.py other CODE. The real relays and the real network are used."""
import os, pathlib, sys, tempfile, time
import rig

side = sys.argv[1]
me = rig.Laptop(tempfile.mkdtemp(), side, BMC_TALK_NET="", RUST_LOG="info,bmc_talk=debug,iroh=debug")
say = lambda *a: print(time.strftime("%H:%M:%S"), *a, flush=True)
try:
    if side == "one":
        me.do("code"); code = rig.until(lambda: me.heard("code"), 60)[-1]
        pathlib.Path("code.txt").write_text(code); say("waiting")
        rig.until(lambda: me.friend and me.friend["on"], 420, "nobody came"); say("joined", me.friend)
        rig.until(lambda: "Hello from the other side" in me.texts(), 30); me.do("say", text="Got it")
        rig.until(lambda: me.call and me.call["stage"] == "ringing", 60); me.do("take", video=True)
        rig.until(lambda: me.frames.get("them", 0) > 150, 60, "no picture came"); say("picture", me.picture("them")[:2], me.friend)
        me.do("screen", node=0, width=1366, height=768, whole=True)
        rig.until(lambda: me.heard("over"), 90)
        say("over", me.heard("over"))
    else:
        time.sleep(int(os.environ.get("LATER", 3))); me.do("link", code=sys.argv[2])
        rig.until(lambda: me.friend and me.friend["on"], 90, f"couldn't join {me.heard('linking')}"); say("joined", me.friend)
        me.do("say", text="Hello from the other side"); rig.until(lambda: "Got it" in me.texts(), 30)
        me.do("ring", video=True); rig.until(lambda: me.call and me.call["stage"] == "talking", 45)
        rig.until(lambda: me.frames.get("them", 0) > 20, 45, "no picture came"); n, t = me.frames["them"], time.time()
        time.sleep(15); rate = (me.frames["them"] - n) / (time.time() - t); say("pictures a second", round(rate, 1), "size", me.picture("them")[:2], "sound", me.level, me.friend)
        assert rate > 15, "the picture isn't smooth"
        rig.until(lambda: me.frames.get("screen", 0) > 30, 45, "no screen came"); say("screen", me.picture("screen")[:2])
        assert me.call["poor"] is False
        me.do("end"); rig.until(lambda: me.heard("over"))
        time.sleep(1)
    say("all good")
finally:
    me.stop(); say("log"); print((me.folder / "log").read_text()[-60000:])
