# What the sandbox can and can't reach, on a normal drive (NTFS) and on one without permissions (exFAT).
param($Exe)
$ErrorActionPreference = "Stop"
$secret = "$env:USERPROFILE\Documents\secret.txt"; New-Item -Force -ItemType Directory (Split-Path $secret) | Out-Null; "private" | Set-Content $secret
$live = "web " + (Select-String '"(https://[^"]+supabase[^"]*)"' "$PSScriptRoot\..\..\core\src\account.rs").Matches[0].Groups[1].Value  # asks for nothing, only that a safe connection works
. "$PSScriptRoot\disks.ps1"
foreach ($d in "X", "Y") {
  "== $d"
  $s = "${d}:\BMC+ Shared\Files"
  $out = & $Exe "${d}:\BMC+ Shared" "read $s\a.txt" "list $s" "write $s\b.txt" "delete $s\b.txt" "read ${d}:\Private\secret.txt" "read $secret" "write $env:USERPROFILE\x.txt" "list $env:USERPROFILE" "write C:\Users\Public\x.txt" "run C:\Windows\System32\where.exe" "net github.com:443" "udp 1.1.1.1:53" "window" "cap $s" "letter ${d}:" "web https://github.com" $live 2>&1
  $out
  # In: the shared folder and the internet. Out: everything else on the PC, and other programs.
  $yes = @($out | Where-Object { $_ -match "^  .* yes$" }).Count; $no = @($out | Where-Object { $_ -match "^  .* no \(" }).Count
  $want = if ($d -eq "X") { 11, 6 } else { 12, 5 }  # exFAT can't keep it from the rest of that drive
  if ($yes -ne $want[0] -or $no -ne $want[1]) { throw "expected $want, got $yes $no" }
}
