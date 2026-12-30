#!/bin/sh
# What the system says about the phone camera. Read off a picture.
clear
mokutil --sb-state
lsmod | grep v4l2loopback; cat /sys/module/v4l2loopback/taint 2>/dev/null
modinfo -F signer v4l2loopback; ls -l /dev/v4l2loopback /dev/video*
for v in /sys/class/video4linux/*; do echo "$v is $(cat $v/name)"; done
ffprobe -hide_banner -f v4l2 "$(cam=$(grep -l 'Phone camera' /sys/class/video4linux/*/name | cut -d/ -f5); echo /dev/$cam)" 2>&1 | grep Stream
ps -eo rss,pcpu,args | grep -E '[b]mc-phone|[f]fmpeg'
systemctl --failed --no-pager -q; ls -l ~/Downloads
