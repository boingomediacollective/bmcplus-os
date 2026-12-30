#!/bin/bash
# Gathers the programs in spread.txt and programs.txt, and the test itself, for a USB stick.   fetch.sh OUT_DIR
# Needs curl, gcc and libx11-dev. A program that can't be downloaded is left out, and the test says so.
set -u; mkdir -p "$1/t"; OUT=$(realpath "$1"); cd "$(dirname "$0")" || exit 1
gcc -O2 -o "$OUT/wins" wins.c -lX11 || exit 1
cp spread.sh spread.txt "$OUT/t/"
{
	grep -v '^#' spread.txt | awk -F'|' '{print $3"\t"$4}'
	awk 'NF==3 {print $2"\t"$3}' programs.txt
} | sort -u | xargs -P 6 -d '\n' -I{} bash -c '
	IFS=$'"'\t'"' read -r file url <<<"$1"
	[ -s "$0/$file" ] || { curl -fsSL --retry 3 --max-time 400 -o "$0/$file.part" "$url" && mv "$0/$file.part" "$0/$file"; } || echo "missing: $file"' "$OUT" {}
rm -f "$OUT"/*.part; du -sh "$OUT"; ls "$OUT"
