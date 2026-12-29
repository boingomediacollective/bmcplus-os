#!/bin/bash
# Installs and opens each program in spread.txt, and writes down what happened. Runs inside bmcOS or the test system.
#   spread.sh FILES_DIR OUT_DIR [NAME...]       FILES_DIR has the installers and "wins" (wins.c, built)
# "opened" means its own window came up and stayed for ten seconds. Whether it looks right is for the pictures to tell.
FILES=$1 OUT=$2; shift 2; HERE=$(cd "$(dirname "$0")"; pwd)
WIN=/usr/lib/bmcplus/windows; S=~/.local/share/bmcplus/windows; [ -w /var/lib/bmcplus/space ] && S=/var/lib/bmcplus/space/windows
mkdir -p "$OUT" ~/Downloads; : > "$OUT/results.txt"
shot() { command -v import >/dev/null && import -window root "$OUT/$1.png"; echo "picture $1" > "$OUT/now"; sleep "${PAUSE:-0}"; }
while IFS='|' read -r name what file url args exe look more; do
	case $name in ''|\#*) continue ;; esac
	[ $# = 0 ] || [[ " $* " == *" ${name// /_} "* ]] || continue
	id=$(tr -c 'A-Za-z0-9\n' - <<<"$name"); look=$look${more:+|$more}
	[ -s "$FILES/$file" ] || { echo "$name|no file" | tee -a "$OUT/results.txt"; continue; }
	sp=$($WIN space "$FILES/$file"); t=$(date +%s); state=
	if [ "$args" != - ]; then
		timeout "${INSTALL:-240}" $WIN run "$FILES/$file" $args > "$OUT/$id.txt" 2>&1; code=$?
		[ $code = 124 ] && { state="installer never finished"; shot "$id-installer"; }
	fi
	took=$(($(date +%s) - t))
	if [ "$exe" = - ]; then
		echo "$name|${state:-installed}|$took s|$what" | tee -a "$OUT/results.txt"; $WIN stop "$sp"; continue
	fi
	if [ "$exe" = '*' ]; then at=$FILES/$file; else at=$S/$sp/drive_c/$exe; fi
	if [ ! -e "$at" ]; then
		shot "$id"; echo "$name|not installed${state:+, $state}|$took s|$what" | tee -a "$OUT/results.txt"; $WIN stop "$sp"; continue
	fi
	t=$(date +%s); $WIN run "$at" >> "$OUT/$id.txt" 2>&1 &
	state="no window"
	for _ in $(seq "${OPEN:-90}"); do sleep 1; "$FILES/wins" | grep -qiE "$look" && { state=opened; break; }; done
	opened=$(($(date +%s) - t)); sleep 10; "$FILES/wins" > "$OUT/$id-windows.txt"
	[ "$state" = opened ] && ! grep -qiE "$look" "$OUT/$id-windows.txt" && state="opened, then closed by itself"
	grep -qi 'winedbg\|program error' "$OUT/$id-windows.txt" && state="$state, with an error"
	shot "$id"
	echo "$name|$state|install $took s, open $opened s|$(du -sm "$S/$sp" 2>/dev/null | cut -f1) MB|$what" | tee -a "$OUT/results.txt"
	$WIN stop "$sp"; sleep 2
done < "$HERE/spread.txt"
echo done > "$OUT/now"
