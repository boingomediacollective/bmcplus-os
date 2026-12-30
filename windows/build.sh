#!/bin/bash
# Makes the Windows program layer that goes into the bmcOS image.   build.sh OUT_DIR      needs docker and curl
# About half an hour on a quick computer, so image/build.sh takes a finished one from the repo's releases when it can.
# GECKO=0 leaves out web pages inside Windows programs, for places that can't reach dl.winehq.org. Never ship that.
set -euo pipefail
mkdir -p "$1"; OUT=$(realpath "$1"); cd "$(dirname "$0")"; . ./versions
WORK=$(mktemp -d "${TMPDIR:-/var/tmp}/bmc-windows.XXXX"); trap 'rm -rf "$WORK"' EXIT
get() {   # get URL FILE SHA256
	curl -fsSL --retry 5 -o "$WORK/$2" "$1"
	echo "$3  $WORK/$2" | sha256sum -c --quiet || { echo "$1 is not the file we expect" >&2; exit 1; }
}
# Wine itself is the slow part and rarely changes, so it is kept apart.
BUILT=$OUT/wine-$(./id wine).tar.gz
if [ ! -e "$BUILT" ]; then
	mkdir "$WORK/wine"
	get "https://codeload.github.com/wine-mirror/wine/tar.gz/$WINE" wine/wine.tar.gz "$WINE_SHA"
	get "https://codeload.github.com/wine-staging/wine-staging/tar.gz/$STAGING" wine/staging.tar.gz "$STAGING_SHA"
	cp -r patches "$WORK/wine/"
	docker build --progress=plain -f Dockerfile.wine -o "$WORK/wine/out" "$WORK/wine"
	mv "$WORK/wine/out/wine.tar.gz" "$BUILT"
fi
mkdir "$WORK/layer" "$WORK/layer/addons"
get "https://github.com/wine-mono/wine-mono/releases/download/wine-mono-$MONO/wine-mono-$MONO-x86.tar.xz" layer/addons/mono.tar.xz "$MONO_SHA"
if [ "${GECKO:-1}" = 1 ]; then for a in x86 x86_64; do
	s=GECKO_SHA_$a; get "https://dl.winehq.org/wine/wine-gecko/$GECKO_VERSION/wine-gecko-$GECKO_VERSION-$a.msi" "layer/addons/gecko-$a.msi" "${!s}"
done; fi
cp Dockerfile finish.sh ../image/parts/windows/packages.txt "$WORK/layer/"; cp "$BUILT" "$WORK/layer/wine-built.tar.gz"
docker build --progress=plain -o "$WORK/out" "$WORK/layer"
mv "$WORK/out/windows-layer.tar.zst" "$OUT/windows-layer-$(./id).tar.zst"
ls -la "$OUT"
