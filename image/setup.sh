#!/bin/sh
# Runs once inside the new system while the image is made.
set -e
# Docker owns /etc/hosts, hostname and resolv.conf here; build.sh writes them.
: > /etc/fstab
: > /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -sf /usr/share/zoneinfo/America/New_York /etc/localtime
echo America/New_York > /etc/timezone
# Windows keeps the laptop's clock in local time. Matching it leaves the clock right in both.
printf '0.0 0 0.0\n0\nLOCAL\n' > /etc/adjtime
echo LANG=C.UTF-8 > /etc/default/locale
cat > /etc/os-release.new <<R
NAME="bmcOS"
PRETTY_NAME="bmcOS $BMC_VERSION Founders Edition"
VERSION_ID="$BMC_VERSION"
ID=bmcplus
ID_LIKE="ubuntu debian"
UBUNTU_CODENAME=resolute
R
rm -f /etc/os-release; mv /etc/os-release.new /etc/os-release

# One person, no administrator rights, no password that works anywhere.
userdel -r ubuntu 2>/dev/null || true
useradd -m -u 1000 -s /bin/bash -G video,render,audio,lpadmin,systemd-journal founder
passwd -l founder >/dev/null
passwd -l root >/dev/null

# The PIN and password live with a system user of their own, and KWin starts our lock screen.
useradd -r -M -d /nonexistent -s /usr/sbin/nologin bmclock
G=/usr/lib/x86_64-linux-gnu/libexec/kscreenlocker_greet
dpkg-divert --quiet --local --rename --divert $G.kde --add $G
rm -f $G.kde
ln -s /usr/bin/bmc-shell $G

# The Terminal asks for its icon by this name.
rm -f /usr/share/icons/hicolor/*/apps/foot.*
mkdir -p /usr/share/icons/hicolor/256x256/apps
cp /usr/share/bmcplus/icons/terminal.png /usr/share/icons/hicolor/256x256/apps/foot.png

mkdir -p /usr/local/share/fonts
cp /usr/share/bmcplus/fonts/*.ttf /usr/local/share/fonts/
fc-cache -f
cp /usr/share/bmcplus/plymouth/*.png /usr/share/plymouth/themes/bmcplus/
rm -r /usr/share/bmcplus/plymouth
printf '[Daemon]\nTheme=bmcplus\nShowDelay=0\nDeviceTimeout=5\nUseSimpledrm=1\n' > /etc/plymouth/plymouthd.conf
update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth /usr/share/plymouth/themes/bmcplus/bmcplus.plymouth 500
update-alternatives --set default.plymouth /usr/share/plymouth/themes/bmcplus/bmcplus.plymouth

systemctl enable bmcplus-session.service bmcplus-ready.path bmcplus-power.path bmcplus-lock.socket NetworkManager.service systemd-timesyncd.service systemd-resolved.service
systemctl mask getty@.service serial-getty@.service console-getty.service autovt@.service \
    plymouth-quit.service plymouth-quit-wait.service NetworkManager-wait-online.service systemd-networkd-wait-online.service \
    systemd-networkd.service systemd-networkd.socket apt-daily.timer apt-daily-upgrade.timer dpkg-db-backup.timer e2scrub_all.timer fstrim.timer \
    motd-news.timer man-db.timer systemd-firstboot.service debug-shell.service emergency.service rescue.service \
    ldconfig.service systemd-pcrmachine.service grub-common.service systemd-hibernate-clear.service 2>/dev/null
systemctl set-default graphical.target
echo 'blacklist pcspkr' > /etc/modprobe.d/bmcplus.conf

K=$(ls /lib/modules)
depmod "$K"
update-initramfs -c -k "$K"
mkdir -p /start
cp /boot/vmlinuz-"$K" /start/vmlinuz
mv /boot/initrd.img-"$K" /start/initrd.img
cp /usr/lib/shim/shimx64.efi.signed.latest /start/bootx64.efi 2>/dev/null || cp /usr/lib/shim/shimx64.efi.signed /start/bootx64.efi
cp /usr/lib/shim/mmx64.efi /start/
cp /usr/lib/grub/x86_64-efi-signed/grubx64.efi.signed /start/grubx64.efi
cp /usr/lib/grub/x86_64-efi-signed/gcdx64.efi.signed /start/gcdx64.efi 2>/dev/null || true
for s in "Medium 26 title" "Regular 18 text" "SemiBold 46 head"; do
	set -- $s
	grub-mkfont -s "$2" -n "Geist$3" -o /start/$3.pf2 /usr/share/bmcplus/fonts/Geist-$1.ttf 2>/dev/null
done
rm -rf /usr/sbin/policy-rc.d /boot/*
rm -rf /var/lib/apt/lists/* /var/cache/apt/* /var/cache/debconf/*-old /var/log/* /usr/lib/x86_64-linux-gnu/cmake
apt-get clean
