# A small bmcOS for trying to lock and erase: the real start script, folders that stay, service and drive layout, without the desktop.
FROM ubuntu:26.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq && mkdir -p /etc/initramfs-tools/conf.d && printf 'MODULES=most\nCOMPRESS=zstd\nRESUME=none\n' > /etc/initramfs-tools/conf.d/bmcplus && \
    apt-get install -y -qq --no-install-recommends linux-image-generic initramfs-tools cryptsetup-bin dmsetup python3 systemd systemd-sysv udev ca-certificates e2fsprogs dosfstools fdisk \
    busybox-initramfs iproute2 kmod zstd systemd-resolved libpam-systemd dbus >/tmp/a.log 2>&1 || (tail -30 /tmp/a.log; false)
COPY files/ /
COPY install/ /
COPY lost/ /
COPY test/ /
RUN useradd -m -u 1000 founder; printf 'VERSION_ID="0.2.0"\n' > /etc/os-release; mkdir -p /usr/local/share/fonts; touch /usr/local/share/fonts/Geist-Regular.ttf; \
    systemctl enable bmcplus-lost.service try.service systemd-networkd.service systemd-resolved.service; systemctl mask getty@.service serial-getty@.service getty.target systemd-networkd-wait-online.service; \
    systemctl set-default graphical.target; K=$(ls /lib/modules); update-initramfs -c -k "$K" && cp /boot/vmlinuz-"$K" /vmlinuz && cp /boot/initrd.img-"$K" /initrd.img
