#!/bin/bash
# Installs and opens each program in spread.txt, and writes down what happened. Runs inside bmcOS or the test system.
#   spread.sh FILES_DIR OUT_DIR [NAME...]       FILES_DIR has the installers and "wins" (wins.c, built)
# With TELL=HOST:PORT, pictures and results also go to tests/boot/vm.py, which runs the virtual laptop. KEEP=0 clears each
# program away once it is tested, for places with little room.
# "opened" means its own window came up and stayed for a while. Whether it looks right is for the pictures to tell.
FILES=$1 OUT=$2; shift 2; HERE=$(cd "$(dirname "$0")"; pwd)
WIN=/usr/lib/bmcplus/windows; S=~/.local/share/bmcplus/windows; [ -w /var/lib/bmcplus/space ] && S=/var/lib/bmcplus/space/windows
mkdir -p "$OUT" ~/Downloads; : > "$OUT/results.txt"
cp "$FILES/wins" "$OUT/wins"; chmod +x "$OUT/wins"; WINS=$OUT/wins   # nothing can be started straight from a USB stick
tell() { [ -z "${TELL:-}" ] || { exec 7<> "/dev/tcp/${TELL%:*}/${TELL#*:}" && echo "$*" >&7 && read -r -t 20 <&7; exec 7>&-; } 2>/dev/null; }
shot() { tell "shot $1"; command -v import >/dev/null && import -window root "$OUT/$1.png"; }
note() { echo "$1" | tee -a "$OUT/results.txt"; tell "say $1"; }
over() { $WIN stop "$sp"; pkill -f /brave/ ; sleep 2; }   # pages that programs open are closed too
clear_last() { [ -z "${sp:-}" ] || [ "${KEEP:-1}" = 1 ] || rm -rf "${S:?}/$sp" ~/.local/share/applications/bmcwin-"$sp"-*; }
while IFS='|' read -r name what file url args exe look more; do
	case $name in ''|\#*) continue ;; esac
	[ $# = 0 ] || [[ " $* " == *" ${name// /_} "* ]] || continue
	case $name in +*) ;; *) clear_last ;; esac   # a "+" program goes into the one before it
	id=$(tr -c 'A-Za-z0-9\n' - <<<"$name"); look=$look${more:+|$more}
	[ -s "$FILES/$file" ] || { note "$name|no file"; continue; }
	sp=$($WIN space "$FILES/$file"); t=$(date +%s); state= took=0
	if [ "$args" != - ]; then
		# Many installers start the program they installed, so "done" is when the installer itself has ended.
		note=$(dirname "$S")/windows-notes/$sp.log; rm -f "$note"; state="installer never finished"
		$WIN run "$FILES/$file" $args > "$OUT/$id.txt" 2>&1 & pid=$!
		for _ in $(seq "${INSTALL:-240}"); do sleep 1; { ! kill -0 $pid 2>/dev/null || grep -q '^ended' "$note" 2>/dev/null; } && { state=; break; }; done
		took=$(($(date +%s) - t)); [ -z "$state" ] || shot "$id-installer"
		sleep 5; $WIN stop "$sp"; wait $pid
	fi
	if [ "$exe" = - ]; then
		note "$name|${state:-installed}|$took s|$what"; over; continue
	fi
	if [ "$exe" = '*' ]; then at=$FILES/$file; [ -w "$FILES" ] || { cp "$at" ~/Downloads/; at=~/Downloads/$file; }; else at=$S/$sp/drive_c/$exe; fi
	if [ ! -e "$at" ]; then
		shot "$id"; note "$name|not installed${state:+, $state}|$took s|$what"; over; continue
	fi
	t=$(date +%s); $WIN run "$at" >> "$OUT/$id.txt" 2>&1 &
	state="no window"
	for _ in $(seq "${OPEN:-90}"); do sleep 1; "$WINS" | grep -qiE "$look" && { state=opened; break; }; done
	opened=$(($(date +%s) - t)); sleep "${SETTLE:-20}"; "$WINS" > "$OUT/$id-windows.txt"
	[ "$state" = opened ] && ! grep -qiE "$look" "$OUT/$id-windows.txt" && state="opened, then closed by itself"
	grep -qi 'winedbg\|program error' "$OUT/$id-windows.txt" && state="$state, with an error"
	shot "$id"
	note "$name|$state|install $took s, open $opened s|$(du -sm "$S/$sp" 2>/dev/null | cut -f1) MB|$what"
	[ "$state" = opened ] || tail -n 6 "$(dirname "$S")/windows-notes/$sp.log" | cut -c1-300 | while read -r l; do note "    $l"; done
	over
done < "$HERE/spread.txt"
tell done
