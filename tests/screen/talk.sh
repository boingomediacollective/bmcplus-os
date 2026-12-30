#!/bin/bash
# Messages and calls on a pretend screen, with a pretend second laptop: SCENE='[[2,"ring",{"video":true}]]' talk.sh WIDTH HEIGHT SCALE < commands
# PRE runs first, with $KEEP_HOME made. LINKED=0 starts before the laptops are joined, EMPTY=1 with nothing written yet. Commands: see session.sh.
# UNDER=kwin uses the real window manager instead (kwin.sh), where screens can be shared.
set -u
HERE=$(cd "$(dirname "$0")"; pwd); OUT=${OUT:-/work}
export BMC_BRAND=${BMC_BRAND:-$OUT/brand} BMC_TALK=${BMC_TALK:-$OUT/talk-target/debug/bmc-talk} KEEP_HOME=$(mktemp -d) NET_DIR=$(mktemp -d)
export BMC_TALK_NET=pretend:$NET_DIR
D=$KEEP_HOME/.local/share/bmc; mkdir -p "$D" "$KEEP_HOME/.config"
echo '{"refresh":"sam","email":"sam@example.com","id":"sam","role":"admin","name":"Sam"}' > "$D/session"
# The desktop's bmc-talk gets a pretend microphone and camera, because there are none here.
printf '#!/bin/bash\n(echo %s; exec cat) | exec "%s" "$@"\n' "'{\"do\":\"choose\",\"mic\":\"pretend\",\"speaker\":\"pretend\",\"camera\":\"pretend\"}'" "$BMC_TALK" > "$KEEP_HOME/talk"; chmod +x "$KEEP_HOME/talk"
python3 "$HERE/friend.py" "$D/talk/sam" "$NET_DIR" "${SCENE:-[]}" > "$KEEP_HOME/friend" 2>&1 & F=$!
trap "kill $F" EXIT
eval "${PRE:-}"
for _ in $(seq 200); do grep -q READY "$KEEP_HOME/friend" && break; kill -0 $F || { cat "$KEEP_HOME/friend"; exit 1; }; sleep .1; done
BMC_TALK=$KEEP_HOME/talk READY=1 "$HERE/${UNDER:-session}.sh" "$@"
grep -v READY "$KEEP_HOME/friend"
