#!/bin/bash
# Under the real window manager with a graphics device: someone calls, asks to help, is let in, sees the real screen
# and opens BMC Hub from the dock with their own pointer. Pictures land in $OUT/tour.
set -u
HERE=$(cd "$(dirname "$0")"; pwd); W=${OUT:-/work}; O=$W/out/tour; mkdir -p "$O"
for l in build brand talk-target; do [ -e "$O/$l" ] || ln -s "$W/$l" "$O/$l"; done
UNDER=kwin OUT=$O KWIN_COMPOSE=O2 LIMIT=90 SCENE='[[0,"ring",{"video":true}],[10,"help",{"say":"ask"}],[20,"save",{"name":"screen","to":"'$O'/seen-1.png"}],
 [20.1,"input",{"input":{"move":[0.329,0.94]}}],[20.8,"input",{"input":{"button":[272,true]}}],[20.9,"input",{"input":{"button":[272,false]}}],[27,"save",{"name":"screen","to":"'$O'/seen-2.png"}],
 [27.1,"input",{"input":{"move":[0.5,0.03]}}],[27.3,"input",{"input":{"button":[272,true]}}],[27.4,"input",{"input":{"button":[272,false]}}],[28.5,"input",{"input":{"key":[35,true]}}],[28.6,"input",{"input":{"key":[35,false]}}],
 [28.7,"input",{"input":{"key":[23,true]}}],[28.8,"input",{"input":{"key":[23,false]}}],[31,"save",{"name":"screen","to":"'$O'/seen-3.png"}]]' "$HERE/talk.sh" 1366 768 <<C | tee "$O/said.txt"
wait 2.5
shot $O/1-ringing.png
click 815 186
wait 1.5
click 815 184
wait 3.5
shot $O/2-call.png
wait 3
click 846 232
click 846 250
click 846 268
click 846 286
wait 2.5
shot $O/3-let-in.png
wait 14
shot $O/4-helped.png
C
grep -v portal "$O/shell.log" | tail -20; grep -v "locale\|portal" "$O/kwin.log" | tail -20
# What the helper saw must be the desktop. A window manager that leaves out our own windows sends black.
python3 - "$O/seen-1.png" "$O/seen-3.png" <<'P'
import sys
from PIL import Image
for f in sys.argv[1:]:
    n = len(set(Image.open(f).convert("RGB").resize((200, 112)).getdata()))
    print(f, n, "colors")
    assert n > 500, "the shared screen is empty"
P
