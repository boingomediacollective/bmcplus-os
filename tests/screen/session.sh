#!/bin/bash
# Runs the shell on a pretend screen and drives it like a person would, for quick looks and tests.
# The window manager here is sway, because KWin needs a graphics device; tests/boot runs the real thing.
#   session.sh WIDTH HEIGHT SCALE < commands
# BEFORE is a program to run beside the shell, such as bmc-drive.
# Commands: say NAME (a shortcut by name, such as "part") | double X Y | click X Y [right] | move X Y | scroll N | drag X1 Y1 X2 Y2 [picture before letting go] | key [ctrl+]NAME | type TEXT | ctrl down|up | wait SECONDS | shot FILE
set -u
W=$1 H=$2 SCALE=$3; HERE=$(cd "$(dirname "$0")"; pwd); OUT=${OUT:-/work}
if [ "$HERE/poke.c" -nt "$OUT/hand" ]; then
  T=$(mktemp -d)
  wayland-scanner client-header "$HERE/poke.xml" "$T/poke-client.h"; wayland-scanner private-code "$HERE/poke.xml" "$T/p.c"
  cc -O1 -o "$OUT/hand" "$HERE/poke.c" "$T/p.c" -I"$T" -lwayland-client -lxkbcommon || exit 1
fi
export XDG_RUNTIME_DIR=$(mktemp -d) HOME=${KEEP_HOME:-$(mktemp -d)} LC_ALL=C.UTF-8 BMC_BRAND=${BMC_BRAND:-$OUT/brand} OUT W H SCALE
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 LIBGL_ALWAYS_SOFTWARE=1 QT_QPA_PLATFORM=wayland
# A lock keeper and a pretend BMC+ of our own. Wi-Fi is pretend too: join any network.
export BMC_LOCK_SOCKET=$XDG_RUNTIME_DIR/lock.sock BMC_API=http://127.0.0.1:${API_PORT:-8931} BMC_SITE=http://127.0.0.1:${API_PORT:-8931}
mkdir "$XDG_RUNTIME_DIR/lock"
"${LOCKD_BIN:-$OUT/build/bmc-lockd}" --socket "$BMC_LOCK_SOCKET" --dir "$XDG_RUNTIME_DIR/lock" --lost "$XDG_RUNTIME_DIR/lost/lost.json" & P1=$!
# A pretend "lost" service. LOST='what a founder wrote' starts with this laptop locked.
export BMC_LOST_DIR=$XDG_RUNTIME_DIR/lost; mkdir "$BMC_LOST_DIR"
[ -z "${LOST:-}" ] || printf '{"locked": true, "erasing": false, "message": "%s"}' "$LOST" > "$BMC_LOST_DIR/lost.json"
python3 "$HERE/pretend-bmc.py" "${API_PORT:-8931}" & P2=$!
python3 -c 'import os, socketserver
class H(socketserver.StreamRequestHandler):
    def handle(self): self.rfile.readline(); self.wfile.write(b"{\"id\":\"me\",\"print\":\"\",\"known\":true,\"kind\":\"laptop\"}\n")
socketserver.ThreadingUnixStreamServer(os.environ["BMC_LOST_DIR"] + "/lost.sock", H).serve_forever()' & P3=$!
# The real health service, reading this computer. HEALTH=0 leaves it out.
export BMC_HEALTH_SOCKET=$XDG_RUNTIME_DIR/health/health.sock; mkdir "$XDG_RUNTIME_DIR/health"
[ "${HEALTH:-1}" = 0 ] || python3 -B "$HERE/pretend-health.py" "$XDG_RUNTIME_DIR/health" 2>/dev/null & P4=$!
trap "kill $P1 $P2 $P3 $P4" EXIT
# READY=1 skips setup: PIN 1234, signed in to BMC+ as Sam.
if [ "${READY:-}" = 1 ]; then
  mkdir -p "$HOME/.local/share/bmc"
  echo '{"refresh":"sam","email":"sam@example.com","id":"sam","role":"admin","name":"Sam"}' > "$HOME/.local/share/bmc/session"
  python3 -c 'import os, socket, time
for _ in range(50):
    try: s = socket.socket(socket.AF_UNIX); s.connect(os.environ["BMC_LOCK_SOCKET"]); break
    except OSError: time.sleep(.1)
s.sendall(b"{\"do\":\"set\",\"pin\":\"1234\"}\n"); s.recv(4096)'
fi
mkdir "$XDG_RUNTIME_DIR/bin"; export PATH=$XDG_RUNTIME_DIR/bin:$PATH
[ "${ONLINE:-1}" = 1 ] && touch "$XDG_RUNTIME_DIR/joined"
cat > "$XDG_RUNTIME_DIR/bin/nmcli" <<'N'
#!/bin/sh
J=$XDG_RUNTIME_DIR/joined
case "$*" in
  *TYPE,STATE*) echo wifi:$([ -e $J ] && echo connected || echo disconnected) ;;
  "radio wifi") echo enabled ;;
  *IN-USE*) [ -e $J ] && echo '*:Studio:82:WPA2' || echo ' :Studio:82:WPA2'; echo ' :Coffee shop:40:' ;;
  *connect*) read -r p; sleep 1; [ "$p" = password1 ] || { echo Secrets were required; exit 4; }; touch $J ;;
esac
N
chmod +x "$XDG_RUNTIME_DIR/bin/nmcli"
export HERE
cat > "$HOME/drive" <<'D'
python3 "$HERE/pretend-kwin.py" "$W" "$H" 2>/work/pk.log &
sleep .3
[ -z "${BEFORE:-}" ] || $BEFORE &
"${SHELL_BIN:-$OUT/build/bmc-shell}" > "${LOG:-$OUT/shell.log}" 2>&1 &
"$OUT/hand" $(awk "BEGIN{print int($W/$SCALE), int($H/$SCALE)}") ${WARM:-2.5} < "$HOME/commands"
kill %1; swaymsg -q exit
D
cat > "$HOME/commands"
cat > "$HOME/config" <<R
output HEADLESS-1 mode ${W}x${H} scale $SCALE bg #000000 solid_color
default_border none
for_window [app_id=".*"] floating enable
exec bash $HOME/drive
R
timeout "${LIMIT:-100}" dbus-run-session sway -c "$HOME/config" 2> "$OUT/sway.log"
