# What the sandbox can and can't reach, on a normal drive (NTFS) and on one without permissions (exFAT).
param($Exe)
$ErrorActionPreference = "Stop"
$secret = "$env:USERPROFILE\Documents\secret.txt"; New-Item -Force -ItemType Directory (Split-Path $secret) | Out-Null; "private" | Set-Content $secret
. "$PSScriptRoot\disks.ps1"
foreach ($d in "X", "Y") {
  "== $d"
  $s = "${d}:\BMC+ Shared\Files"
  $out = & $Exe --try-sandbox "${d}:\BMC+ Shared" "read $s\a.txt" "list $s" "write $s\b.txt" "delete $s\b.txt" "read ${d}:\Private\secret.txt" "read $secret" "write $env:USERPROFILE\x.txt" "list $env:USERPROFILE" "write C:\Users\Public\x.txt" "run C:\Windows\System32\where.exe" "net github.com:443" "udp 1.1.1.1:53" 2>&1
  $out
}
