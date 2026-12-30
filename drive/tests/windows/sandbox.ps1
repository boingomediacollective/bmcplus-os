# What the sandbox can and can't reach, on a normal drive (NTFS) and on one without permissions (exFAT).
param($Exe)
$ErrorActionPreference = "Stop"
$secret = "$env:USERPROFILE\Documents\secret.txt"; New-Item -Force -ItemType Directory (Split-Path $secret) | Out-Null; "private" | Set-Content $secret
$bad = 0
function Drive($letter, $fs) {
  $vhd = "$env:TEMP\$fs.vhdx"
  "create vdisk file=`"$vhd`" maximum=3000 type=expandable`nselect vdisk file=`"$vhd`"`nattach vdisk`ncreate partition primary`nformat fs=$fs quick`nassign letter=$letter" | diskpart | Out-Null
  New-Item -ItemType Directory "${letter}:\BMC+ Shared\Files", "${letter}:\Private" | Out-Null
  "private" | Set-Content "${letter}:\Private\secret.txt"; "shared" | Set-Content "${letter}:\BMC+ Shared\Files\a.txt"
}
Drive X ntfs; Drive Y exfat
foreach ($d in "X", "Y") {
  "== $d"
  $s = "${d}:\BMC+ Shared\Files"
  $out = & $Exe --try-sandbox "${d}:\BMC+ Shared" "read $s\a.txt" "list $s" "write $s\b.txt" "delete $s\b.txt" "read ${d}:\Private\secret.txt" "read $secret" "write $env:USERPROFILE\x.txt" "list $env:USERPROFILE" "write C:\Users\Public\x.txt" "run C:\Windows\System32\where.exe" "net github.com:443" "udp 1.1.1.1:53" 2>&1
  $out
}
