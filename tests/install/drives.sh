#!/bin/bash
# Pretend drives for trying the installer in a virtual laptop.   drives.sh DIR
# laptop.img: 128 GB with a Windows-like layout and random files. windows.img: a stick that can reinstall Windows.
set -euo pipefail
cd "$1"
rm -f laptop.img windows.img vars.fd
truncate -s 125069950976 laptop.img
sfdisk -q laptop.img <<S
label: gpt
size=100M, type=U
size=16M, type=E3C9E316-0B5C-4DB8-817D-F92DF00215AE
size=100G, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, name="Basic data partition"
type=DE94BBA4-06D1-4D40-A16A-BFD50179D6AC
S
mkfs.fat -F 32 --offset 2048 laptop.img 102400 >/dev/null
printf '\xeb\x52\x90NTFS    ' | dd of=laptop.img bs=1 seek=$((117 * 1048576)) conv=notrunc status=none
dd if=/dev/urandom of=laptop.img bs=1M seek=200 count=32 conv=notrunc status=none
truncate -s 300M windows.img
echo 'start=2048, type=c, bootable' | sfdisk -q --label dos windows.img
mkfs.fat -F 32 -n ESD-USB --offset 2048 windows.img 305152 >/dev/null
mkdir -p w/sources; echo x | tee w/sources/boot.wim w/sources/install.swm > w/bootmgr.efi
mcopy -s -i windows.img@@1M w/* ::; rm -r w
