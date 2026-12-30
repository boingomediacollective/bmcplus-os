#!/bin/bash
# Installs and opens real Windows programs with a Windows layer, on a pretend screen, the way the desktop does.
#   run.sh LAYER OUT_DIR          needs docker and curl. Pictures and logs go to OUT_DIR
set -euo pipefail
LAYER=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); cd "$(dirname "$0")/../.."
W=$(mktemp -d "${TMPDIR:-/var/tmp}/bmc-wintest.XXXX"); trap 'rm -rf "$W"' EXIT
mkdir "$W/files"
while read -r sum name url; do
	[ -n "$url" ] || continue
	curl -fsSL --retry 5 -o "$W/files/$name" "$url"
	echo "$sum  $W/files/$name" | sha256sum -c --quiet
done < tests/windows/programs.txt
ln "$LAYER" "$W/layer.tar.zst" 2>/dev/null || cp "$LAYER" "$W/layer.tar.zst"
cp -r image/parts/windows/packages.txt image/parts/windows/files/usr/lib/bmcplus/windows image/parts/windows/files/usr/lib/bmcplus/windows-tools tests/windows/inside.sh "$W/"
cat > "$W/Dockerfile" <<'D'
FROM ubuntu:26.04
RUN printf 'Acquire::Retries "5";\n' > /etc/apt/apt.conf.d/80retries && apt-get update -qq
COPY packages.txt /tmp/
RUN DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $(grep -v '^#' /tmp/packages.txt) zstd unzip xvfb openbox xdotool x11-utils imagemagick libgl1-mesa-dri fonts-noto-core >/dev/null
COPY layer.tar.zst /
RUN tar -C / --zstd -xf /layer.tar.zst && rm /layer.tar.zst && (userdel -r ubuntu; useradd -m -u 1000 founder)
COPY windows /usr/lib/bmcplus/windows
COPY windows-tools /usr/lib/bmcplus/windows-tools
COPY inside.sh /
RUN printf '#!/bin/sh\necho "$1" >> /tmp/opened.txt\n' > /usr/bin/xdg-open && chmod 755 /usr/bin/xdg-open
COPY files/ /files/
D
docker build -q -t bmc-wintest "$W" >/dev/null
chmod 777 "$OUT"
[ "${MAKE_ONLY:-0}" = 1 ] || docker run --rm --privileged --shm-size 1g -v "$OUT:/out" bmc-wintest runuser -u founder -- env HOME=/home/founder bash /inside.sh
