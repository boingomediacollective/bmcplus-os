# The checker reads files from the internet, so it runs as someone who owns nothing.
useradd -r -M -d /nonexistent -s /usr/sbin/nologin bmcjudge
chmod 755 /usr/lib/bmcplus/guard-list /etc/NetworkManager/dispatcher.d/50-bmcplus-guard
systemctl enable bmcplus-firewall.service bmcplus-guard.service
# Our own service fetches the list, when there is room and internet.
systemctl disable clamav-freshclam.service nftables.service 2>/dev/null || true
systemctl mask clamav-freshclam.service clamav-freshclam-once.timer nftables.service 2>/dev/null || true
[ -x /usr/bin/bmc-guard ]
