#!/usr/bin/env python3
"""A pretend BMC+ on this computer, for trying sign-in. pretend-bmc.py PORT
   sam@example.com / right-password is a founder, viewer@example.com / right-password isn't."""
import http.server, json, sys


class Bmc(http.server.BaseHTTPRequestHandler):
    def reply(self, status, body):
        out = json.dumps(body).encode()
        self.send_response(status); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(out))); self.end_headers(); self.wfile.write(out)

    def do_POST(self):
        q = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or "{}")
        if "grant_type=password" in self.path:
            who = q.get("email", "").split("@")[0]
            if q.get("password") != "right-password" or who not in ("sam", "viewer"):
                return self.reply(400, {"error_code": "invalid_credentials"})
            return self.reply(200, {"access_token": who, "refresh_token": who, "expires_in": 3600, "user": {"id": who}})
        if "grant_type=refresh_token" in self.path:
            return self.reply(200, {"access_token": q["refresh_token"], "refresh_token": q["refresh_token"], "expires_in": 3600})
        self.reply(200, {})

    def do_GET(self):
        who = self.headers.get("Authorization", "")[7:]
        self.reply(200, [{"role": "admin" if who == "sam" else "viewer", "display_name": who.title()}])

    def log_message(self, *a): pass


http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Bmc).serve_forever()
