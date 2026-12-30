systemctl enable bmcplus-disk.service
chmod 755 /usr/lib/bmcplus/disk /usr/lib/bmcplus/may-write /usr/lib/bmcplus/started-well /etc/initramfs-tools/hooks/bmcplus-disk
