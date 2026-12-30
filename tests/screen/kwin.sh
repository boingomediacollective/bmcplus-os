#!/bin/bash
# The desktop under the real window manager without a graphics device, for sharing screens and helping:
#   KEEP_HOME=folder [BMC_TALK=...] kwin.sh WIDTH HEIGHT < commands        (commands: see kwin-hand.cpp)
# Needs kwin-wayland and kwin-common.
set -u
W=$1 H=$2; HERE=$(cd "$(dirname "$0")"; pwd); OUT=${OUT:-/work}
if [ "$HERE/kwin-hand.cpp" -nt "$OUT/kwin-hand" ]; then
  Q=$(pkg-config --cflags --libs Qt6Gui Qt6DBus); g++ -std=c++20 -fPIC -O1 -w -o "$OUT/kwin-hand" "$HERE/kwin-hand.cpp" -I/usr/include/KWayland $Q -lKWaylandClient || exit 1
fi
export XDG_RUNTIME_DIR=$(mktemp -d) HOME=${KEEP_HOME:-$(mktemp -d)} LC_ALL=C.UTF-8 BMC_BRAND=${BMC_BRAND:-$OUT/brand} OUT W H HERE
export KWIN_COMPOSE=${KWIN_COMPOSE:-Q} KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 LIBGL_ALWAYS_SOFTWARE=1 QT_QUICK_BACKEND=${QT_QUICK_BACKEND:-} XDG_CURRENT_DESKTOP=KDE
export BMC_LOCK_SOCKET=$XDG_RUNTIME_DIR/lock.sock BMC_API=http://127.0.0.1:${API_PORT:-8931} BMC_SITE=http://127.0.0.1:${API_PORT:-8931}
mkdir "$XDG_RUNTIME_DIR/lock"
"$OUT/build/bmc-lockd" --socket "$BMC_LOCK_SOCKET" --dir "$XDG_RUNTIME_DIR/lock" & P1=$!
python3 "$HERE/pretend-bmc.py" "${API_PORT:-8931}" & P2=$!
trap "kill $P1 $P2" EXIT
python3 -c 'import os,socket,time; time.sleep(.3); s=socket.socket(socket.AF_UNIX); s.connect(os.environ["BMC_LOCK_SOCKET"]); s.send(b"{\"do\":\"set\",\"pin\":\"1234\"}\n"); s.recv(999)'
cat > "$HOME/commands"
cat > "$HOME/drive" <<'D'
#!/bin/bash
export QT_QPA_PLATFORM=wayland
${SHELL_ENV:+env $SHELL_ENV} "$OUT/build/bmc-shell" > "$OUT/shell.log" 2>&1 &
sleep "${WARM:-4}"
"$OUT/kwin-hand" < "$HOME/commands" 2>&1 | grep -v locale
kill %1
D
chmod +x "$HOME/drive"
cat > "$HOME/all" <<'D'
pipewire > "$OUT/pipewire.log" 2>&1 & A=$!
sleep .5; wireplumber > "$OUT/wireplumber.log" 2>&1 & B=$!
timeout "${LIMIT:-60}" kwin_wayland --virtual --width "$W" --height "$H" --no-lockscreen --exit-with-session "$HOME/drive" > "$OUT/kwin.log" 2>&1
kill $A $B
D
dbus-run-session bash "$HOME/all"
