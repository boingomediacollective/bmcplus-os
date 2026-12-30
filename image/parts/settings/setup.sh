systemctl enable bmcplus-tune.service bmcplus-tune-now.path bluetooth.service cups.socket cups.path avahi-daemon.service
systemctl disable cups.service ssh.service ssh.socket 2>/dev/null || true
# Each laptop makes its own key when it is needed. One made here would be the same on all of them.
rm -f /etc/ssh/ssh_host_*
# Printing pages is for programs on this laptop only.
sed -i 's/^Browsing .*/Browsing No/; s/^Listen localhost:631/#&/' /etc/cups/cupsd.conf
sed -i 's/^WebInterface .*/WebInterface No/' /etc/cups/cupsd.conf
