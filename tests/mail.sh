#!/bin/bash
# Starts a mail server of its own (Dovecot for reading, a pretend one for sending) with a mailbox in it, then runs a command.
#   mail.sh COMMAND...      needs the package dovecot-imapd; run it as root in a throwaway container
# The mailbox: ada@studio.test, password "right horse". IMAP on 127.0.0.1:1143 (STARTTLS), SMTP on 127.0.0.1:1587 (STARTTLS).
set -eu
D=$(mktemp -d); chmod 755 "$D"; export BMC_TEST_MAIL=$D; HERE=$(cd "$(dirname "$0")"; pwd)
id mailtest >/dev/null 2>&1 || useradd -r mailtest
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=mail.test -addext subjectAltName=DNS:mail.test -keyout "$D/key" -out "$D/crt" 2>/dev/null
# The same server by a name, as if it were far away: there, a certificate nobody vouches for must end it.
grep -q mail.test /etc/hosts || echo 127.0.0.1 mail.test >> /etc/hosts
python3 "$HERE/screen/pretend-mail.py" fill "$D/mail"
chown -R mailtest "$D/mail"; U=$(id -u mailtest) G=$(id -g mailtest)
echo "ada@studio.test:{PLAIN}right horse" > "$D/users"
cat > "$D/conf" <<C
dovecot_config_version = 2.4.0
dovecot_storage_version = 2.4.0
base_dir = $D/run
state_dir = $D/state
log_path = $D/log
protocols = imap
listen = 127.0.0.1
mail_driver = maildir
mail_path = $D/mail
mail_uid = $U
mail_gid = $G
mail_home = $D/mail
first_valid_uid = 1
ssl = yes
ssl_server_cert_file = $D/crt
ssl_server_key_file = $D/key
auth_mechanisms = plain login
passdb passwd-file {
  passwd_file_path = $D/users
}
userdb static {
  fields {
    uid = $U
    gid = $G
    home = $D/mail
  }
}
service imap-login {
  inet_listener imap {
    port = 1143
  }
  inet_listener imaps {
    port = 0
  }
}
namespace inbox {
  inbox = yes
  separator = /
  mailbox Sent {
    special_use = \\Sent
    auto = subscribe
  }
  mailbox Drafts {
    special_use = \\Drafts
    auto = subscribe
  }
  mailbox Trash {
    special_use = \\Trash
    auto = subscribe
  }
  mailbox Archive {
    special_use = \\Archive
    auto = create
  }
}
C
dovecot -F -c "$D/conf" & P1=$!
python3 "$HERE/screen/pretend-mail.py" serve "$D/sent.txt" "$D/crt" "$D/key" & P2=$!
trap 'kill $P1 $P2; [ -z "${SHOWLOG:-}" ] || cat "$D/log"; rm -rf "$D"' EXIT
sleep 1.5
"$@"
