# Installs BMC+ Share like a person would, shares a drive and takes pictures of the window.
param($Exe, $Out)
$ErrorActionPreference = "Stop"
New-Item -Force -ItemType Directory $Out | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type 'using System; using System.Runtime.InteropServices; public class W { [DllImport("user32.dll")] public static extern IntPtr FindWindow(string c, string n); [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h); [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr a, IntPtr b); }'
function Shot($n) { $b = [Windows.Forms.SystemInformation]::VirtualScreen; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; [Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size); $i.Save("$Out\$n.png") }
# Waits for the program itself, not for what it starts.
function Run($e, $a) { $p = if ($a) { Start-Process $e $a -PassThru } else { Start-Process $e -PassThru }; if (!$p.WaitForExit(40000)) { Shot "stuck"; throw "$e $a is stuck" } }
$place = "$env:LOCALAPPDATA\Programs\BMC+ Share\BMC+ Share.exe"; $set = "$env:LOCALAPPDATA\BMC+ Share"
Run $Exe "--yes"; Start-Sleep 12; Shot "1-first"
if (!(Test-Path $place)) { throw "not installed" }
if (!(Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\BMC+ Share.lnk")) { throw "no Start menu entry" }
if (!(Get-ItemProperty HKCU:\Software\Microsoft\Windows\CurrentVersion\Run)."BMC+ Share") { throw "doesn't start with Windows" }
$h = [W]::FindWindow([NullString]::Value, "BMC+ Share"); if ($h -eq 0) { Get-Content "$set\log.txt"; throw "no window" }
$h | Out-Null
# Tab to the first drive and press it, then again for the link page.
[Windows.Forms.SendKeys]::SendWait("{TAB}"); [Windows.Forms.SendKeys]::SendWait("{ENTER}"); Start-Sleep 8; Shot "2-shared"
$s = Get-Content "$set\share.json" | ConvertFrom-Json; "shared: $($s.saved.place)"
[W]::PostMessage($h, 16, 0, 0) | Out-Null; Start-Sleep 2
if ([W]::IsWindowVisible($h)) { throw "closing should hide it" }
if (!(Get-Process "BMC+ Share")) { throw "closing should keep sharing" }
Run $place; Start-Sleep 2; if (![W]::IsWindowVisible($h)) { throw "opening again should show it" }
Shot "3-again"
Get-Process "BMC+ Share" | Format-Table Id, Name, WorkingSet64
Get-Content "$set\log.txt"
Run $place "--uninstall --yes"; Start-Sleep 5
if (Test-Path $place) { throw "still there" }
if (Get-Process "BMC+ Share" -ErrorAction SilentlyContinue) { throw "still running" }
if ((Get-ItemProperty HKCU:\Software\Microsoft\Windows\CurrentVersion\Run)."BMC+ Share") { throw "still starts with Windows" }
"all good"
