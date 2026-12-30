"""A pretend phone for the virtual laptop: it sends files the way LocalSend does, and is a camera the way a phone's browser is.
Needs zbarimg, node with playwright-core, and Chrome. The laptop's two phone ports are reached at 127.0.0.1."""
import http.client, json, os, pathlib, ssl, subprocess, threading

HERE = pathlib.Path(__file__).parent
PORTS = ",".join(f"hostfwd=tcp:127.0.0.1:{p}-:{p}" for p in (53317, 53318))
loose = ssl.create_default_context(); loose.check_hostname = False; loose.verify_mode = ssl.CERT_NONE


def ask(path, body, port=53317):
    c = http.client.HTTPSConnection("127.0.0.1", port, context=loose, timeout=70)
    try:
        c.request("POST", path, body=body); r = c.getresponse(); return r.status, r.read()
    except OSError as e:
        return 0, str(e).encode()
    finally:
        c.close()


def send(say):
    """Offers two files, and gives them if the person says yes."""
    files = {"a": ("Premiere night.jpg", (HERE / "../../phone/src/waiting.jpg").read_bytes()), "b": ("Notes from the phone.txt", b"Written on a phone.\n" * 5000)}
    info = {"alias": "Sam’s Pixel", "version": "2.0", "deviceModel": "Pixel 9", "deviceType": "mobile", "fingerprint": "pretend", "port": 53317, "protocol": "https", "download": False}
    code, r = ask("/api/localsend/v2/prepare-upload", json.dumps({"info": info, "files": {k: {"id": k, "fileName": n, "size": len(b), "fileType": "image/jpeg" if k == "a" else "text/plain"} for k, (n, b) in files.items()}}))
    say(f"offer answered with {code} {'' if code == 200 else r[:200]}")
    if code != 200:
        return
    r = json.loads(r)
    for k, t in r["files"].items():
        say(f"{files[k][0]}: {ask(f'/api/localsend/v2/upload?sessionId={r['sessionId']}&fileId={k}&token={t}', files[k][1])[0]}")


class Phone:
    def __init__(self, out): self.out, self.film = out, None
    def say(self, words):
        print("phone:", words, flush=True)
        with open(self.out / "phone.txt", "a") as f: f.write(words + "\n")

    def do(self, what, shot):
        if what == "send": threading.Thread(target=send, args=(self.say,), daemon=True).start()
        elif what == "camera":
            shot("square-code")
            r = subprocess.run(["zbarimg", "-q", "--raw", "-Sdisable", "-Sqrcode.enable", self.out / "square-code.png"], capture_output=True, text=True)
            self.say("the square code says " + (r.stdout.strip() or "nothing"))
            if r.stdout.startswith("https://"):
                self.film = subprocess.Popen(["node", HERE / "phone.js", "https://127.0.0.1:53318/" + r.stdout.strip().split("/", 3)[3], self.out], stdin=subprocess.PIPE, text=True)
        elif what == "end" and self.film:
            self.film.stdin.close()
            try: self.film.wait(15)
            except subprocess.TimeoutExpired: self.film.kill()
