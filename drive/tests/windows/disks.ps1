# Two pretend external drives: X: as Windows formats them, Y: as most are sold.
function Drive($letter, $fs) {
  $vhd = "$env:TEMP\$fs.vhdx"
  "create vdisk file=`"$vhd`" maximum=3000 type=expandable`nselect vdisk file=`"$vhd`"`nattach vdisk`ncreate partition primary`nformat fs=$fs quick`nassign letter=$letter" | diskpart | Out-Null
  New-Item -ItemType Directory "${letter}:\BMC+ Shared\Files", "${letter}:\Private" | Out-Null
  "private" | Set-Content "${letter}:\Private\secret.txt"; "shared" | Set-Content "${letter}:\BMC+ Shared\Files\a.txt"
}
Drive X ntfs; Drive Y exfat
