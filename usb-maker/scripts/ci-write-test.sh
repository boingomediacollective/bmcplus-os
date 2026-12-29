#!/bin/bash
# Writes a test image to an attached disk image with the app's own code, then
#   scripts/ci-write-test.sh [image to use instead of a small test one]
# It checks the result with separate tools. For CI only: it loosens a system rule.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
swift build --product usbmaker-selftest
TOOL="$(swift build --show-bin-path)/usbmaker-selftest"

if [ $# -gt 0 ]; then
  IMG="$1"
else
# The OS image: MBR with one FAT32 partition, the same layout bmcOS uses.
hdiutil create -quiet -size 96m -layout MBRSPUD -fs "MS-DOS FAT32" -volname BMCPLUS -type UDIF "$WORK/src.dmg"
hdiutil convert -quiet "$WORK/src.dmg" -format UDTO -o "$WORK/src.cdr"
IMG="$WORK/bmcplus-os-0.0.1-x86_64.img"
mv "$WORK/src.cdr" "$IMG"
python3 - "$IMG" <<'PY'
import hashlib, json, os, sys
p = sys.argv[1]
json.dump({"name": "bmcOS", "version": "0.0.1", "file": os.path.basename(p), "size": os.path.getsize(p),
           "sha256": hashlib.sha256(open(p, "rb").read()).hexdigest()}, open(p[:-4] + ".json", "w"))
PY
fi

# The "stick": already formatted and mounted, like one fresh from the shop.
hdiutil create -quiet -size 1500m -type SPARSE -layout GPTSPUD -fs "MS-DOS FAT32" -volname OLDSTICK "$WORK/stick.sparseimage"
DISK="$(hdiutil attach "$WORK/stick.sparseimage" | awk 'NR==1{print $1}')"
echo "Stand-in stick: $DISK"
# Nobody can type a password here, so this throwaway Mac allows the right
# the prompt is for, for this one disk. Everything else runs as it does for a person.
sudo security authorizationdb write "sys.openfile.readwrite./dev/r$(basename "$DISK")" allow
"$TOOL" "$(basename "$DISK")" "$IMG"

# Compare with cmp, on a fresh attach that isn't mounted.
hdiutil detach "$DISK" 2>/dev/null || true
DISK="$(hdiutil attach -nomount "$WORK/stick.sparseimage" | awk 'NR==1{print $1}')"
sudo cmp -n "$(stat -f %z "$IMG")" "$IMG" "/dev/r$(basename "$DISK")"
diskutil list "$DISK"
diskutil list "$DISK" | grep -q BMCPLUS
if diskutil list "$DISK" | grep -q OLDSTICK; then echo "The old volume is still there"; exit 1; fi
hdiutil detach "$DISK"
echo "The copy is exact"
