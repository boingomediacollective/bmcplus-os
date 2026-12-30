#!/usr/bin/env python3
"""The other founder's laptop, for looking at Messages and calls: friend.py DATA_FOLDER NET_FOLDER [SCENE]
   Links with the conversation in DATA_FOLDER, writes a few messages, then says READY and waits for the desktop.
   SCENE is a list of [seconds after the desktop connects, what, {more}], sent to this laptop's bmc-talk."""
import json, os, pathlib, sys, tempfile, time
sys.path.insert(0, str(pathlib.Path(__file__).parents[2] / "talk/tests"))
keep, net = pathlib.Path(sys.argv[1]), sys.argv[2]
os.environ["NET"] = "pretend:" + net
os.makedirs(net, exist_ok=True)
import rig

home = pathlib.Path(tempfile.mkdtemp())
alex = rig.Laptop(home, "Alex Monroe")
if os.environ.get("LINKED", "1") == "1":
    keep.mkdir(parents=True); (home / "Sam").mkdir(); (home / "Sam/keep").symlink_to(keep)
    sam = rig.Laptop(home, "Sam")
    rig.link(sam, alex)
    if os.environ.get("EMPTY") != "1":
        def say(who, other, text="", **more):
            n = len(other.items); who.do("say", text=text, **more); rig.until(lambda: len(other.items) > n)
            return max(other.items.values(), key=lambda i: (i["at"], i["seq"]))
        art = pathlib.Path(os.environ.get("BMC_BRAND", "/work/brand")) / "walls"
        still = next((p for p in sorted(art.rglob("*")) if p.suffix in (".jpg", ".png")), None)
        notes = home / "Episode 4 shot list.pdf"; notes.write_bytes(b"%PDF-1.4\n" + b"0" * 412000)
        rough = home / "Rough cut v3.mp4"; rough.write_bytes(b"0" * 3_400_000)
        say(alex, sam, "Morning. The rough cut of episode 4 is up on the drive.")
        say(sam, alex, "Watching it now. The cold open is so much better than last week.")
        q = say(alex, sam, "Can we push the premiere to Friday at 8? The trailer needs one more pass, and I want the captions checked first: https://bmcplus.tv/premieres")
        say(alex, sam, files=[str(notes)])
        rig.talk(alex, sam, video=True); time.sleep(2.2); alex.do("end"); rig.until(lambda: not sam.call and not alex.call)
        mine = max((i for i in sam.items.values() if not i["mine"] and "premiere" in i["text"]), key=lambda i: i["seq"])
        say(sam, alex, "Friday works. I’ll move it.", reply=mine["id"])
        sam.do("mark", id=mine["id"], mark="like")
        if still: say(alex, sam, "New key art, what do you think?", files=[str(still)])
        say(sam, alex, "", card=dict(page="shows", id="s1", name="Night Shift", about="6 videos"))
        last = say(sam, alex, "Love it. Use it for the show page too.")
        alex.do("mark", id=last["id"], mark="love"); alex.do("seen")
        rig.until(lambda: any(i["theirs"] for i in sam.items.values()))
        say(alex, sam, files=[str(rough)])
    sam.stop()
    rig.until(lambda: not alex.friend["on"])
print("READY", flush=True)
rig.until(lambda: alex.friend and alex.friend["on"], 60) if os.environ.get("LINKED", "1") == "1" else None
print("connected" if alex.friend and alex.friend["on"] else "waiting", flush=True)
start = time.time()
for at, what, more in sorted(json.loads(sys.argv[3]) if len(sys.argv) > 3 else [], key=lambda s: s[0]):
    time.sleep(max(0, start + at - time.time()))
    if what == "code": print("CODE", flush=True)
    alex.do(what, **more)
time.sleep(20); print(alex.call, alex.friend, alex.heard("oops"), alex.heard("over"), flush=True); time.sleep(80)
