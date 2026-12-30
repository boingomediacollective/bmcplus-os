#!/bin/bash
# How often the defender is wrong about harmless programs, how fast it is and how much memory it takes.
#   false-alarms.sh BMC_GUARD WORK    Needs the internet, 7z, clamav-freshclam. Results go to WORK/report.txt
set -u
G=$(realpath "$1"); HERE=$(cd "$(dirname "$0")"; pwd); mkdir -p "$2"; W=$(realpath "$2"); cd "$W"; mkdir -p in out models
exec > >(tee report.txt) 2>&1
for m in PE all Win32 Win64 Dot_Net; do sh "$HERE/../fetch-model.sh" "models/$m" "EMBER2024_$m" && sha256sum "models/$m"; done
grep -v '^#' "$HERE/harmless.txt" | tr '|' '\t' | xargs -P 6 -d '\n' -n 1 bash -c 'IFS=$'"'\t'"' read -r f u <<<"$1"; [ -s "in/$f" ] || curl -fsSL --retry 2 -m 400 -A Mozilla/5.0 -o "in/$f" "$u" || { rm -f "in/$f"; echo "not fetched: $f"; }' _
ls in | xargs -P 4 -d '\n' -I{} sh -c '7z x -y -bd -bb0 "-oout/{}" "in/{}" >/dev/null 2>&1'
# Packed programs inside packed programs, one level down.
find out -type f \( -iname '*.7z' -o -iname '*.msi' -o -iname '*.cab' \) -size +100k | head -200 | xargs -P 4 -d '\n' -I{} sh -c '7z x -y -bd "-o{}.d" "{}" >/dev/null 2>&1'
find in out -type f -size -128M -print0 | xargs -0 -n 200 -P 4 sh -c 'for f; do [ "$(head -c2 "$f" | tr -d "\0")" = MZ ] && echo "$f"; done' _ > files.txt
echo "$(ls in | wc -l) installers, $(wc -l < files.txt) Windows programs and parts in them, $(tr '\n' '\0' < files.txt | du -cm --files0-from=- | tail -1 | cut -f1) MB"
: > nolist
for m in models/*; do
	n=$(basename "$m"); s=$(date +%s)
	tr '\n' '\0' < files.txt | xargs -0 -P 4 -n 100 "$G" scores nolist "$m" > "scores-$n.txt" 2> "err-$n.txt"; [ -s "err-$n.txt" ] && head -3 "err-$n.txt"
	awk -v n="$n" -v s=$(( $(date +%s) - s )) '{t++; for (l = 1; l <= 6; l++) if ($1 >= L[l]) c[l]++} BEGIN {split("0.5 0.9 0.95 0.99 0.995 0.999", L, " ")} END {printf "%-8s %d files in %d s; at or over", n, t, s; for (l = 1; l <= 6; l++) printf "  %s: %d", L[l], c[l]; print ""}' "scores-$n.txt"
done
for n in PE all; do echo "== highest, $n"; sort -rn "scores-$n.txt" | head -25 | cut -c1-150; echo "== installers, $n"; grep ' in/' "scores-$n.txt" | sort -rn; done
echo "== one 100 MB program"; big=$(tr '\n' '\0' < files.txt | xargs -0 ls -S | head -1); ls -l "$big" | cut -c1-120; /usr/bin/time -f "%e s, %M KB" "$G" scores nolist models/PE "$big"
echo "== nothing but the model"; /usr/bin/time -f "%e s, %M KB" "$G" scores nolist models/PE "$HERE/harmless.txt"
if [ -n "${LIST:-1}" ]; then
	# The real service, as it is in the image.
	echo "== the list"; P="$HERE/../../image/parts/guard/files"; L=/var/lib/bmcplus/guard-list
	sudo install "$G" /usr/bin/bmc-guard; sudo install -D -t /usr/lib/bmcplus "$P/usr/lib/bmcplus/guard-list"
	sudo install -m 644 "$P/etc/apparmor.d/local/usr.bin.freshclam" /etc/apparmor.d/local/; sudo apparmor_parser -r /etc/apparmor.d/usr.bin.freshclam
	sudo install -m 644 -t /etc/systemd/system "$P/etc/systemd/system/bmcplus-guard-list.service"; sudo systemctl daemon-reload
	s=$(date +%s); sudo systemctl start bmcplus-guard-list || sudo aa-status | grep fresh
	echo "$(( $(date +%s) - s )) s"; sudo journalctl -u bmcplus-guard-list --no-pager -o cat | tail -15; sudo ls -l $L; sudo install -m 644 $L/list list
	tr '\n' '\0' < files.txt | /usr/bin/time -f "%e s, %M KB" xargs -0 "$G" scores list none > known.txt; echo "harmless files the list calls harmful: $(grep -c ' known ' known.txt)"; grep ' known ' known.txt | head
fi
