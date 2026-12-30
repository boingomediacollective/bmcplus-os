#!/bin/bash
# Runs once, as root, after Wine is built: adds .NET (Mono) and web page support (Gecko), and makes the C: drive
# every new space starts from.
set -euo pipefail
W=/usr/lib/bmcplus/wine FRESH=/usr/lib/bmcplus/windows-start
mkdir -p $W/share/wine/mono $W/share/wine/gecko
tar -xJf /tmp/addons/mono.tar.xz -C $W/share/wine/mono
for f in /tmp/addons/gecko-*.msi; do [ ! -e "$f" ] || msiextract -C $W/share/wine/gecko "$f" >/dev/null; done

install -d -o founder $FRESH
run() { runuser -u founder -- env HOME=/home/founder WINEPREFIX=$FRESH WINEDEBUG=-all WINEDLLOVERRIDES=winemenubuilder.exe=d PATH=$W/bin:$PATH "$@"; }
run timeout 300 wine wineboot -i
reg() { run wine reg add "$@" /f >/dev/null; }
# Smooth text like the rest of bmcOS, and window frames drawn by bmcOS.
reg 'HKCU\Control Panel\Desktop' /v FontSmoothing /t REG_SZ /d 2
reg 'HKCU\Control Panel\Desktop' /v FontSmoothingType /t REG_DWORD /d 2
reg 'HKCU\Control Panel\Desktop' /v FontSmoothingOrientation /t REG_DWORD /d 1
reg 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' /v AppsUseLightTheme /t REG_DWORD /d 0
# Wine only takes .NET and web page support from a folder on a drive with a letter. A program's box has no drive for
# bmcOS itself, so both are linked into C: and pointed to.
mono=$(echo $W/share/wine/mono/wine-mono-*)
runuser -u founder -- mkdir -p $FRESH/drive_c/windows/mono
ln -sfn "$mono" $FRESH/drive_c/windows/mono/mono-2.0
reg 'HKCU\Software\Wine\Mono' /v RuntimePath /t REG_SZ /d 'C:\windows\mono\mono-2.0'
for at in $W/share/wine/gecko/wine-gecko-*; do
	[ -d "$at" ] || continue
	n=$(basename "$at"); v=${n#wine-gecko-}; v=${v%%-*}; bits=64; [ "${n%x86}" = "$n" ] || bits=32
	ln -sfn "$at" "$FRESH/drive_c/windows/$n"
	reg "HKLM\\Software\\Wine\\MSHTML\\$v" /v GeckoPath /t REG_SZ /d "C:\\windows\\$n" /reg:$bits
done
run wine wineboot -s >/dev/null || true
run wineserver -w
[ -e $FRESH/system.reg ] && [ -e $FRESH/user.reg ]

# Windows' own files are the ones Wine came with. Links to those save about a gigabyte in every space. The ones
# installers like to replace stay real files, because a link would lead them to a file they can't change.
cd $FRESH/drive_c/windows
for pair in system32:x86_64-windows syswow64:i386-windows; do
	from=$W/lib/wine/${pair#*:}
	find "${pair%%:*}" -type f -size +4k | while IFS= read -r f; do
		n=$(basename "$f")
		case ${n,,} in atl[0-9]*|concrt*|msvc[pr]*|ucrtbase*|vcruntime*|vcomp*|vccorlib*|d3dcompiler*|d3dx*|x3daudio*|xactengine*|xapofx*|xaudio*|xinput*|mfc*|msvbvm*|msxml*|gdiplus*|riched*) continue ;; esac
		[ -f "$from/$n" ] && cmp -s "$f" "$from/$n" && ln -sf "$from/$n" "$f"
	done
done
rm -rf $FRESH/drive_c/users/founder/{Desktop,Documents,Downloads,Music,Pictures,Videos} $FRESH/dosdevices/z: $FRESH/drive_c/windows/Installer
rm -f $FRESH/dosdevices/com*
chown -R -h founder $FRESH
du -sh $W $FRESH
