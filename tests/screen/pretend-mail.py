"""A mailbox to look at, and a mail server that only writes down what it is given. For tests/mail.sh."""
import base64, os, socketserver, ssl, sys
from email.message import EmailMessage
from email.utils import format_datetime
from datetime import datetime, timedelta, timezone

def fill(path):
    now = datetime.now(timezone.utc)
    def put(i, who, address, subject, text, html=None, seen=True, minutes=0, files=(), folder=""):
        m = EmailMessage()
        m["From"], m["To"], m["Subject"], m["Message-ID"] = f"{who} <{address}>", "Ada Bell <ada@studio.test>", subject, f"<{i}@studio.test>"
        at = now - timedelta(minutes=minutes); m["Date"] = format_datetime(at)
        m.set_content(text)
        if html: m.add_alternative(html, subtype="html")
        for name, data in files: m.add_attachment(data, maintype="application", subtype="octet-stream", filename=name)
        d = os.path.join(path, folder, "cur"); os.makedirs(d, exist_ok=True)
        for x in ("new", "tmp"): os.makedirs(os.path.join(path, folder, x), exist_ok=True)
        name = os.path.join(d, f"{int(at.timestamp())}.M{i}.test:2,{'S' if seen else ''}")
        open(name, "wb").write(bytes(m)); os.utime(name, (at.timestamp(),) * 2)
    for i in range(58): put(100 + i, "Studio News", "news@studio.test", f"Update {58 - i}", "Short note.", minutes=3000 + i * 700)
    put(1, "Bo Reyes", "bo@studio.test", "Cut two is ready", "Have a look when you can.\n\n> Is it done?\n\nhttps://bmcplus.tv/preview", minutes=300, files=[("Cut two notes.txt", b"1:20 trim\n")])
    put(2, "BMC+ Weekly", "weekly@studio.test", "This week on BMC+", "See the web version.", minutes=90, seen=False, html="""<html><head><style>.a{color:red}</style></head><body><div style="display:none">Preview text</div>
<table width=600 background="http://tracker.test/bg.png"><tr><td><h1>This week</h1><p>Three premieres and <b>one live show</b>.</p><img src="http://tracker.test/poster.png" alt="Night Shift poster"><ul><li>Night Shift, Friday</li><li>Low Tide, Saturday</li></ul>
<p><a href="https://bmcplus.tv/week">See everything</a></p><img src="http://tracker.test/open.gif" width=1 height=1></td></tr></table><script>alert(1)</script></body></html>""")
    put(3, "Zoë Lind", "zoe@studio.test", "Shoot on Friday", "Hi Ada,\n\nWe meet at the old bridge at 9. Bring the long lens and something warm.\n\nZoë", minutes=12, seen=False)

class One(socketserver.StreamRequestHandler):
    def say(self, s): self.wfile.write(s.encode() + b"\r\n")
    def handle(self):
        out = open(sys.argv[2], "ab"); self.say("220 test"); ok = False
        while line := self.rfile.readline():
            l = line.strip().decode(); up = l.upper()
            if up.startswith("EHLO"): self.wfile.write(b"250-test\r\n250-SIZE 25000000\r\n250-STARTTLS\r\n250 AUTH PLAIN LOGIN\r\n")
            elif up == "STARTTLS":
                self.say("220 go"); c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(sys.argv[3], sys.argv[4])
                self.request = c.wrap_socket(self.request, server_side=True); self.setup()
            elif up.startswith("AUTH PLAIN"):
                part = l.split()
                if len(part) < 3: self.say("334 "); part.append(self.rfile.readline().strip().decode())
                ok = base64.b64decode(part[2]).split(b"\0")[-1] == b"right horse"
                self.say("235 ok" if ok else "535 no")
            elif up.startswith(("MAIL", "RCPT")): out.write(line); self.say("250 ok" if ok else "530 no")
            elif up == "DATA":
                self.say("354 go")
                while (d := self.rfile.readline()) not in (b".\r\n", b""): out.write(d)
                out.flush(); self.say("250 taken")
            elif up == "QUIT": self.say("221 bye"); return
            else: self.say("250 ok")

if sys.argv[1] == "fill": fill(sys.argv[2])
else:
    socketserver.ThreadingTCPServer.allow_reuse_address = True
    socketserver.ThreadingTCPServer(("127.0.0.1", 1587), One).serve_forever()
