#!/bin/bash
# Makes the bmcOS USB image.   build.sh OUT_DIR [VERSION]     needs root, docker, mtools, dosfstools, squashfs-tools
# BRAVE=0 leaves Brave out. LEVEL=3 makes a quick, larger image for testing. AI=0 leaves the defender's learned model out.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(realpath -m "$1"); VERSION=${2:-0.1.0}; LEVEL=${LEVEL:-17}
WORK=$(mktemp -d "${TMPDIR:-/var/tmp}/bmc-image.XXXX"); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
# Windows programs: a finished layer from windows/build.sh, or the matching one from this repo's releases.
# WINDOWS=0 leaves them out.
LAYER=image/parts/windows/windows-layer.tar.zst; NAME=windows-layer-${WINDOWS_ID:-$(windows/id)}.tar.zst
rm -f "$LAYER"
if [ "${WINDOWS:-1}" = 1 ]; then
  [ -e "windows/out/$NAME" ] || gh release download windows-layer --pattern "$NAME" --dir windows/out ||
    { echo "No $NAME yet. Run the \"Windows layer\" workflow or windows/build.sh windows/out, or use WINDOWS=0." >&2; exit 1; }
  ln "windows/out/$NAME" "$LAYER" 2>/dev/null || cp "windows/out/$NAME" "$LAYER"
fi
docker build --progress=plain -f image/Dockerfile --build-arg BMC_VERSION="$VERSION" --build-arg BRAVE="${BRAVE:-1}" --build-arg AI="${AI:-1}" --target system -t bmc-system . >/dev/null
C=$(docker create bmc-system true)
docker cp -q "$C:/start" "$WORK/start"
docker cp -q "$C:/usr/share/bmcplus/grub" "$WORK/grub"
HERE=$PWD; cd "$WORK"
# Straight from docker to the compressed system, so nothing is unpacked here. Docker leaves its own versions of
# the files excluded below; -p points them at ours.
docker export "$C" | mksquashfs - system.img -tar -comp zstd -Xcompression-level "$LEVEL" -b 256K -no-progress -quiet -noappend \
  -p "etc/resolv.conf s 777 0 0 ../run/systemd/resolve/stub-resolv.conf" \
  -p "etc/hostname s 777 0 0 ../usr/lib/bmcplus/hostname" -p "etc/hosts s 777 0 0 ../usr/lib/bmcplus/hosts" \
  -wildcards -e start .dockerenv etc/resolv.conf etc/hostname etc/hosts 'dev/*'
docker rm "$C" >/dev/null

ID=$(od -An -N4 -tx4 /dev/urandom | tr -d ' ' | tr a-f A-F); UUID=${ID:0:4}-${ID:4}
mkdir -p usb/EFI/BOOT usb/EFI/ubuntu usb/boot/grub usb/bmcplus
cp start/bootx64.efi usb/EFI/BOOT/BOOTX64.EFI
cp start/grubx64.efi start/mmx64.efi usb/EFI/BOOT/
cp start/vmlinuz start/initrd.img usb/bmcplus/
mv system.img usb/bmcplus/
# The installer checks these before it erases anything, and again after copying.
(cd usb/bmcplus; set -- $(sha256sum system.img vmlinuz initrd.img | cut -d' ' -f1)
 printf '{"version":"%s","sha256":{"system.img":"%s","vmlinuz":"%s","initrd.img":"%s"}}\n' "$VERSION" "$1" "$2" "$3" > about.json)
[ "$(stat -c %s usb/bmcplus/system.img)" -lt 4294967295 ] || { echo "The system is over 4 GB, which the USB can't hold." >&2; exit 1; }
cp -r grub/*.png grub/icons usb/boot/grub/
cp "$HERE/image/theme.txt" usb/boot/grub/
sed "s/@ID@/$UUID/g" "$HERE/image/grub.cfg" > usb/boot/grub/grub.cfg
printf 'search --no-floppy --set=root --fs-uuid %s\nset prefix=($root)/boot/grub\nconfigfile /boot/grub/grub.cfg\n' "$UUID" > usb/EFI/ubuntu/grub.cfg
echo "bmcOS $VERSION. Start your laptop from this USB. Don't change the files on it." > "usb/READ ME.txt"

NAME=bmcplus-os-$VERSION-x86_64
MIB=$(( $(du -sm --apparent-size usb | cut -f1) + 48 ))
rm -f "$OUT/$NAME.img"
truncate -s $((MIB + 1))M "$OUT/$NAME.img"
echo 'start=2048, type=c, bootable' | sfdisk -q --label dos "$OUT/$NAME.img"
mkfs.fat -F 32 -n BMCPLUS -i "$ID" -h 2048 --offset 2048 "$OUT/$NAME.img" $((MIB * 1024)) >/dev/null
mcopy -s -i "$OUT/$NAME.img@@1M" usb/* ::
SIZE=$(stat -c %s "$OUT/$NAME.img"); SUM=$(sha256sum "$OUT/$NAME.img" | cut -d' ' -f1)
printf '{"name":"bmcOS","version":"%s","file":"%s.img","size":%s,"sha256":"%s"}\n' "$VERSION" "$NAME" "$SIZE" "$SUM" > "$OUT/$NAME.json"
cat "$OUT/$NAME.json"; ls -la usb/bmcplus
