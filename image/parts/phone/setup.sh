# The camera driver has to be there, and signed, or the phone camera can't work with Secure Boot on.
K=$(ls /lib/modules)
M=$(find "/lib/modules/$K" -name 'v4l2loopback.ko*')
[ -n "$M" ]
case $M in *.zst) zstd -dcq "$M" ;; *) cat "$M" ;; esac | tail -c 2000 | grep -aq 'Canonical Ltd. Kernel Module Signing'
[ -x /usr/bin/bmc-phone ]
