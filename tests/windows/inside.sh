#!/bin/bash
# The checks themselves. Runs as the desktop's user inside the test system made by run.sh.
export DISPLAY=:5 XDG_RUNTIME_DIR=/tmp/run LC_ALL=C.UTF-8
mkdir -p -m 700 $XDG_RUNTIME_DIR ~/Downloads ~/Documents ~/Desktop ~/.local/share/bmc
echo "do not show this" > ~/.local/share/bmc/session
Xvfb :5 -screen 0 1366x768x24 >/dev/null 2>&1 & sleep 1; openbox >/dev/null 2>&1 &
WIN=/usr/lib/bmcplus/windows; S=~/.local/share/bmcplus/windows; E=~/.local/share/applications; bad=0
ok() { if eval "$2"; then echo "ok      $1"; else echo "FAILED  $1"; bad=$((bad + 1)); import -window root "/out/failed-$bad.png"; fi; }
shot() { import -window root "/out/$1.png"; }
seen() { local i; for i in $(seq $((${2:-60} * 2))); do xdotool search --onlyvisible --name "$1" >/dev/null 2>&1 && return 0; sleep .5; done; return 1; }
gone() { local i; for i in $(seq $((${2:-40} * 2))); do xdotool search --onlyvisible --name "$1" >/dev/null 2>&1 || return 0; sleep .5; done; return 1; }
front() { xdotool search --onlyvisible --name "$1" windowactivate --sync; sleep .7; }
until_true() { local i; for i in $(seq 60); do eval "$1" && return 0; sleep .5; done; return 1; }
rm -f /tmp/opened.txt; cp /files/* ~/Downloads/; cd ~/Downloads

echo "--- An installer made with NSIS, 64-bit (Notepad++)"
t=$(date +%s); $WIN run npp.8.8.5.Installer.x64.exe > /tmp/npp.txt & 
ok "the installer opens" 'seen "Installer Language" 90'; echo "        after $(($(date +%s) - t)) seconds, the first time"
front "Installer Language"; xdotool key Return; seen "Notepad\+\+ .*Setup"; sleep 1; shot npp-installer
for i in 1 2 3 4 5; do front "Notepad\+\+ .*Setup"; xdotool key Return; sleep 1.5; done
until_true 'grep -q "^installed" /tmp/npp.txt'; sleep 3; shot npp-installed; front "Notepad\+\+ .*Setup" && xdotool key Return
ok "Notepad++ shows up in the dock's list" 'grep -q "installed bmcwin-npp-notepad" /tmp/npp.txt'
N=$(ls $E/bmcwin-npp-*.desktop | head -1); cat "$N"
ok "with its own icon" '[ -s "$(sed -n s/^Icon=//p "$N")" ] && ! grep -q icons/program.png "$N"'
ok "no shortcut files are left on the desktop" '[ -z "$(ls ~/Desktop)" ]'
seen "Notepad\+\+( .Admin.*)?$" 30 || { $(sed -n s/^Exec=//p "$N") & seen "Notepad\+\+( .Admin.*)?$"; }
front "Notepad\+\+( .Admin.*)?$"; xdotool type "Hello from bmcOS"; sleep 1; shot npp
ok "it opens" 'seen "Notepad\+\+( .Admin.*)?$" 5'
xdotool key ctrl+s; sleep 2; shot npp-save; ok "its window has the name bmcOS looks for" 'xprop -id $(xdotool search --onlyvisible --name "Notepad\+\+( .Admin.*)?$" | head -1) WM_CLASS | grep -qi "$(sed -n s/^StartupWMClass=//p "$N")"'
xdotool key Escape; $WIN stop npp; ok "everything in a space can be closed at once" 'gone "Notepad" 20'

echo "--- An MSI installer (7-Zip)"
$WIN run 7z2501-x64.msi > /tmp/7z.txt & ok "the installer opens" 'seen "7-Zip.*Setup" 90'; sleep 2; shot 7z-1
front "7-Zip.*Setup"; xdotool key alt+n; sleep 1; xdotool mousemove 471 492 click 1; sleep .5; xdotool key alt+n; sleep 1; xdotool key alt+n; sleep 1; xdotool key alt+i
until_true 'grep -q "^installed" /tmp/7z.txt'; sleep 3; shot 7z-2; xdotool key alt+f; gone "7-Zip.*Setup" 10
cat /tmp/7z.txt; Z=$(ls $E/bmcwin-7z*.desktop $E/bmcwin-program-*.desktop 2>/dev/null | head -1)
ok "7-Zip is in the list" '[ -n "$Z" ]'; sp=$(sed -n s/^X-BMC-Windows=//p "$Z")
$(sed -n s/^Exec=//p "$Z") & ok "it opens from the list" 'seen "7-Zip" 60'; sleep 2; shot 7z
$(sed -n s/^Exec=//p "$Z") & ok "a second window opens next to it, in the same space" 'until_true "[ \$(xdotool search --onlyvisible --class 7zfm | wc -l) -ge 2 ]"'
until_true '[ -z "$(jobs -pr | tail -n +99)" ]'

echo "--- A 32-bit installer (7-Zip for old computers), and .NET (KeePass)"
$WIN run 7z2501.exe & ok "a 32-bit program opens" 'seen "7-Zip.*Setup" 90'; sleep 1; shot 32bit; $WIN stop
mkdir -p ~/Documents/KeePass; unzip -q -o keepass.zip -d ~/Documents/KeePass; $WIN run ~/Documents/KeePass/KeePass.exe &
ok "a .NET program opens" 'seen "KeePass" 90'; sleep 4; shot dotnet; $WIN stop

echo "--- What a program can see"
printf 'dir /a Z:\\ > C:\\out.txt 2>&1\r\ntype Z:\\.local\\share\\bmc\\session >> C:\\out.txt 2>&1\r\necho saved > Z:\\Documents\\from-windows.txt\r\necho %%USERPROFILE%% >> C:\\out.txt\r\n' > ~/Downloads/look.bat
$WIN run look.bat; cat $S/look/drive_c/out.txt
ok "a program can save in Documents" '[ -s ~/Documents/from-windows.txt ]'
ok "a program can't read the BMC+ sign-in" '[ -s $S/look/drive_c/out.txt ] && ! grep -q "do not show" $S/look/drive_c/out.txt'
printf 'start https://example.com/a?b=1^&c=2\r\nstart "" "file:///etc/passwd"\r\nping -n 4 127.0.0.1 >nul\r\n' > ~/Downloads/web.bat
$WIN run web.bat; ok "a web address opens outside, and nothing but web addresses" '[ "$(cat /tmp/opened.txt)" = "https://example.com/a?b=1&c=2" ]'
ok "a broken file gives a reason" '(printf "MZ broken" > broken.exe; $WIN run broken.exe | tee /dev/stderr | grep -q ^failed)'

echo "--- Size and taking away"
du -sh $S/*
ok "removing takes away the program and its files" '$WIN remove $(basename "$Z" .desktop); [ ! -e "$Z" ] && [ ! -e "$S/$sp" ]'
ok "Documents are untouched by that" '[ -s ~/Documents/from-windows.txt ]'
echo; [ $bad = 0 ] && echo "All good." || echo "$bad problems."
exit $bad
