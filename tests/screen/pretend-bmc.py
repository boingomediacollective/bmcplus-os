#!/usr/bin/env python3
"""A pretend BMC+ on this computer, for trying sign-in and BMC Hub. pretend-bmc.py PORT
   sam@example.com / right-password is a founder, viewer@example.com / right-password isn't.
   It forgets everything when it stops. ART=folder serves pictures; BARE=1 starts with an empty site; BROKEN=1 refuses all changes."""
import datetime, http.server, json, os, re, sys, threading, urllib.parse, uuid

NOW = datetime.datetime.now(datetime.timezone.utc)
at = lambda hours: (NOW + datetime.timedelta(hours=hours)).isoformat()
day = lambda n: (datetime.date.today() + datetime.timedelta(days=n)).isoformat()
GB = 1 << 30


def series(id, name, section="Shows", published=True, **more):
    return dict(dict(id=id, name=name, category="Drama", description="A " + name + " story.", cover_url=None, published=published, created_at=at(-500), year="2026", rating="TV-14", backdrop_url=None, publish_at=None, tags=[],
                     featured=False, sort_order=0, advisory="", coming_soon=False, coming_when="", studio_id=None, section=section, trailer_key=None, card_tall_url=None, card_wide_url="/art/" + id + ".jpg", hero_wide_url=None,
                     hero_tall_url=None, page_url=None, credits=[], hero_label="", hero_text="", hero_order=None, hero_mark=""), **more)


def episode(id, of, number, name, video, published=True, **more):
    return dict(dict(id=id, series_id=of, number=number, name=name, description="", thumbnail_url="/art/" + of + ".jpg", video_key=video, duration_seconds=1420, aired_on=None, published=published, rating="", publish_at=None, advisory="", unlisted=False), **more)


def stream(id, name, hours, **more):
    return dict(dict(id=id, name=name, description="Live from the studio.", category="Live", background_url=None, starts_at=at(hours), is_live=False, ended=False, published=True, auto=False, signal_off_at=None, slow_mode=0, pinned=None), **more)


PEOPLE = [dict(id=i, email=e, name=n, role=r, joined=at(-j), last_sign_in=at(-l), confirmed=c, suspended=s, saved=3, watched=w, last_watched=at(-l) if w else None, scope=None) for i, e, n, r, j, l, c, s, w in (
    ("sam", "sam@example.com", "Sam", "admin", 4000, 1, True, False, 12), ("alex", "alex@example.com", "Alex", "admin", 3900, 6, True, False, 7), ("jo", "jo@example.com", "Jo Rivera", "production_manager", 900, 30, True, False, 4),
    ("viewer", "viewer@example.com", "Viewer", "viewer", 700, 9, True, False, 5), ("new", "newcomer@example.com", "", "viewer", 3, 3, False, False, 0), ("bad", "loud@example.com", "Loud One", "viewer", 600, 200, True, True, 1))]
T = dict(
    series=[series("s1", "The Beginning", featured=True, hero_order=0, backdrop_url="/art/s1.jpg"), series("s2", "The Awakening", "Movies", False, publish_at=at(50)), series("s3", "What's Up", "Skits"), series("s4", "Night Shift", cover_url="/art/s1.jpg", featured=True, hero_order=1, hero_text="New episodes every Friday")],
    episodes=[episode("e1", "s1", 1, "First light", "first-light.mp4"), episode("e2", "s1", 2, "Rooftop", "rooftop.mp4"), episode("e3", "s1", 3, "Last train", None, False), episode("e4", "s2", 1, "The Awakening", "awakening.mp4", False),
              episode("e5", "s3", 1, "What's Up", "whats-up.mp4")],
    streams=[stream("l1", "The Live Experience", 5), stream("l2", "Behind the scenes", 75, published=False, background_url="/art/s1.jpg"), stream("l3", "First stream", -400, ended=True)],
    premieres=[dict(title_id="e4", starts_at=at(50), duration_minutes=95, stream_path="", ended_at=None, updated_at=at(-3), chat_enabled=True, countdown_style="classic", countdown_message="", countdown_count=True, duration_seconds=5700)],
    scripts=[dict(id="c1", title="Night Shift, episode 1", project="Night Shift", notes="Second draft", file_path="sam/c1.pdf", file_name="night-shift-1.pdf", file_size=240000, created_by="sam", created_at=at(-30), updated_at=at(-30), production_company="BMC Productions"),
             dict(id="c2", title="Last train", project="The Beginning", notes="", file_path="sam/c2.pdf", file_name="last-train.pdf", file_size=180000, created_by="sam", created_at=at(-300), updated_at=at(-300), production_company="")],
    locations=[dict(id="p1", name="Rooftop on 5th", address="500 5th Ave, New York", maps_url=None, location_type="Rooftop", cover_path="sam/p1/a.jpg", created_by="sam", created_at=at(-60), updated_at=at(-60), description="Open view south. Best an hour before sunset.", shot_ideas="Wide from the water tank", listing_url="https://example.com/roof", price="$120 an hour", listing_details=None, production_company=""),
               dict(id="p2", name="Corner diner", address="12 Main St, Yonkers", maps_url=None, location_type="Restaurant", cover_path=None, created_by="sam", created_at=at(-90), updated_at=at(-90), description="", shot_ideas="", listing_url=None, price=None, listing_details=None, production_company="")],
    location_photos=[dict(id="f1", location_id="p1", path="sam/p1/a.jpg", label="View", position=0, created_at=at(-60)), dict(id="f2", location_id="p1", path="sam/p1/b.jpg", label="Door", position=1, created_at=at(-60))],
    live_defaults=[dict(id=1, name="BMC Live", description="Live from the studio", background_url=None)],
    admin_log=[dict(id=9, at=at(-1), actor="sam", action="update", kind="series", name="The Awakening"), dict(id=8, at=at(-26), actor="sam", action="insert", kind="locations", name="Rooftop on 5th")],
    live_chat=[], chat_timeouts=[], chat_blocked_words=[dict(word="spoiler")],
    studios=[dict(id="y1", name="YouthOutside Films", logo_url="/art/s3.jpg", created_at=at(-400))],
    home_rows=[dict(key="custom:k1", title="Fan favorites", mark="bmc", logo_url=None, series_ids=["s1", "s4"], position=2, hidden=False, created_at=at(-50), shape="")],
    announcements=[dict(id="n1", title="Two new shows this week", body="Night Shift starts Friday, and The Beginning is back with new episodes.", published=True, banner=True, published_at=at(-20), created_at=at(-21)),
                   dict(id="n2", title="Premiere night", body="Watch it together with us.", published=False, banner=False, published_at=None, created_at=at(-2))],
    daily_views=[dict(day=day(-6 + i), episode_id="e1", views=v) for i, v in enumerate([84, 96, 71, 108, 139, 117, 128])])
T["os_laptops"] = [dict(dict(id=i, name=n, model=m, kind=k, version="0.2.0", last_seen=at(-h), state=s, message="", ordered_at=None, did=d, did_at=at(-.2)), **x) for i, n, m, k, h, s, d, x in (
    ("me", "Sam’s laptop", "Gateway GWTN156-11BL", "laptop", 0, "fine", "", {}), ("a", "Alex’s laptop", "Gateway GWTN156-11BL", "laptop", 3, "fine", "", {}),
    ("u", "Alex’s USB", "bmcOS on a USB", "usb", 30, "lock", "", dict(message="If you found it, please contact support@bmcplus.tv.")), ("o", "Old laptop", "Gateway GWTN156-11BL", "laptop", 50, "erase", "erased", {}))]
def health(i, h, **f): return dict(laptop=i, at=at(-h), facts=dict(dict(battery=dict(percent=64, health=93, charging=True), drive=dict(kind="mmc", used=10), space=dict(total=118e9, free=71e9), memory=dict(total=3.9e9, free=1.4e9, waits=0), heat=dict(now=51, top=78), safe=dict(firewall=True, defender=True)), **f))
def crash(i, n, h, times, kind, program, what, trace="", done=None): return dict(laptop=i, id=n * 32, kind=kind, program=program, what=what, trace=trace, version="0.2.0", times=times, last_at=at(-h), done_at=done)
T["os_health"] = [health("me", .2), health("a", 3, battery=dict(percent=41, health=48, charging=False), space=dict(total=118e9, free=9e9))]
T["os_crashes"] = [crash("a", "a", 4, 3, "program", "brave", "SIGSEGV", "n/a (brave + 0x41b2c)\n__libc_start_main (libc.so.6)"), crash("a", "b", 26, 1, "stop", "", ""), crash("me", "c", 50, 1, "service", "bmcplus-disk", "TimeoutExpired", "run (subprocess.py:554)\nnews (disk:811)", at(-49))]
if os.environ.get("NO_HEALTH"): del T["os_health"], T["os_crashes"]
FILES = [dict(name=n, size=int(s * GB), modified=int((NOW.timestamp() - h * 3600) * 1000), locked=False) for n, s, h in (("first-light.mp4", 1.4, 400), ("rooftop.mp4", 1.2, 300), ("awakening.mp4", 5.8, 20), ("whats-up.mp4", .4, 90), ("Trailer cut 2.mp4", .2, 2))]
TRASH = [dict(name="old-cut.mp4", size=GB, modified=int((NOW.timestamp() - 700 * 3600) * 1000), locked=False)]
STATS = [dict(episode_id="e1", viewers=23, finished=14, seconds=21000, last_watched=at(-2)), dict(episode_id="e5", viewers=17, finished=15, seconds=9000, last_watched=at(-5)), dict(episode_id="e2", viewers=9, finished=3, seconds=8000, last_watched=at(-9))]
if os.environ.get("LIVE"):
    T["streams"][0].update(is_live=True, starts_at=at(-1), background_url="/art/s1.jpg")
    T["live_chat"] = [dict(id="m%d" % i, stream_id="l1", user_id=u, name=n, body=b, created_at=at(-.5), hidden=False, role=r) for i, (u, n, b, r) in enumerate([("viewer", "Viewer", "This looks amazing!", "viewer"), ("jo", "Jo Rivera", "Sound is good on our side.", "staff"), ("bad", "Loud One", "FIRST FIRST FIRST", "viewer")])]
if os.environ.get("BARE"):
    PEOPLE = PEOPLE[:1]
    for k in T: T[k] = T[k] if k == "live_defaults" else []
    FILES, TRASH, STATS = [], [], []
IDS = {"sam": "00000000-0000-0000-0000-000000000001", "viewer": "00000000-0000-0000-0000-000000000002"}   # the shared drive wants real ones
LOCK = threading.Lock()
SENT = {}
KEPT = {}   # pictures and scripts that were added


class Bmc(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def reply(self, status, body, kind="application/json"):
        out = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(out))); self.end_headers()
        if self.command == "HEAD": return
        try: self.wfile.write(out)
        except BrokenPipeError: pass

    def handle_any(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        url = urllib.parse.urlsplit(self.path); path = url.path; q = dict(urllib.parse.parse_qsl(url.query, keep_blank_values=True))
        verb = self.command; body = json.loads(raw) if raw[:1] in (b"{", b"[") else {}
        if path.startswith("/auth/v1/") and path != "/auth/v1/user": return self.auth(url.query, body)
        if path.startswith("/up/"): return self.reply(503 if path.endswith("/live") else 200, {})
        if path.startswith("/art/") or "/object/public/" in path or "/object/signed/" in path: return self.art(path)
        who = self.headers.get("Authorization", "")[7:] or re.sub(r".*bmc-token=([^;]*).*", r"\1", self.headers.get("Cookie", ""))
        who = re.sub(r"^h\.(.*)\.s$", r"\1", who)
        if path == "/auth/v1/user": return self.reply(200, {"id": IDS[who]}) if who in IDS else self.reply(401, {})
        if path == "/rest/v1/profiles": return self.reply(200, [{"role": "admin" if who == "sam" else "viewer", "display_name": who.title()}])
        if who != "sam": return self.reply(403, {"message": "not allowed"})
        if verb != "GET" and os.environ.get("BROKEN") and "/rpc/" not in path and "/sign/" not in path: return self.reply(403, {"message": "refused"})
        with LOCK:
            if path == "/invite": PEOPLE.append(dict(PEOPLE[-1], id=uuid.uuid4().hex, email=body["email"], name="", role="viewer", confirmed=False, suspended=False)); return self.reply(200, {"ok": True})
            if path.startswith("/rest/v1/rpc/admin_") and "target" in body:
                if os.environ.get("BROKEN"): return self.reply(403, {"message": "refused"})
                who = next(p for p in PEOPLE if p["id"] == body["target"])
                if path.endswith("delete_account"): PEOPLE.remove(who)
                for a, b in (("new_name", "name"), ("new_role", "role"), ("new_scope", "scope"), ("suspend", "suspended")):
                    if a in body: who[b] = body[a]
                return self.reply(204, b"")
            if path.endswith("/admin_list_accounts"): return self.reply(200, [{k: v for k, v in p.items() if k != "scope"} for p in PEOPLE])
            if path.endswith("/admin_staff_scopes"): return self.reply(200, [dict(id=p["id"], studio_scope=p["scope"]) for p in PEOPLE if p["scope"]])
            if path.endswith("/os_crash_done"): next(c for c in T["os_crashes"] if c["id"] == body["crash"])["done_at"] = at(0) if body["done"] else None; return self.reply(204, b"")
            if path.startswith("/rest/v1/os_") and path.split("/")[-1] not in T: return self.reply(404, {"code": "PGRST205", "message": "Could not find the table 'public.%s' in the schema cache" % path.split("/")[-1]})
            if "/rpc/os_laptop_" in path: return self.laptop(path.split("os_laptop_")[1], body)
            if path.startswith("/rest/v1/rpc/"):
                return self.reply(200, dict(admin_watch_stats=STATS, admin_account_stats=[dict(accounts=41, watched_this_week=18)] if STATS else [dict(accounts=2, watched_this_week=0)], watching_now=[dict(user_id="viewer", name="Viewer", avatar=None, since=at(0), email="viewer@example.com"), dict(user_id="jo", name="Jo Rivera", avatar=None, since=at(0), email="jo@example.com")]).get(path.split("/")[-1], []))
            if path.startswith("/rest/v1/"): return self.table(verb, path.split("/")[-1], q, body)
            if path.startswith("/storage/v1/object/sign/"): return self.reply(200, [dict(path=p, signedURL="/object/signed/" + p) for p in body["paths"]])
            if path.startswith("/storage/v1/") and verb == "POST": KEPT[os.path.basename(path)] = raw
            if path.startswith("/storage/v1/"): return self.reply(200, raw if verb == "GET" else {"Key": path})
            if path == "/video/library": return self.library(verb, q, body, raw)
        self.reply(404, {"message": "no such thing"})

    # The rules themselves are tested against the real SQL in tests/lost; this only plays along.
    def laptop(self, what, q):
        rows = T["os_laptops"]; l = next((r for r in rows if r["id"] == q["laptop"]), None)
        if what == "join": return self.reply(204, b"")
        if what == "erase_ask": return self.reply(200, "ticket")
        if what == "erase" and q["ticket"] != "ticket": return self.reply(400, {"message": "That took a while. Start again."})
        if what == "forget": rows.remove(l)
        l.update(dict(lock=dict(state="lock", did="", message=q.get("new_message", "")), release=dict(state="fine", message=""), erase=dict(state="erase", did=""), rename=dict(name=q.get("new_name", ""))).get(what, {}))
        if what == "release" and os.environ.get("BMC_LOST_DIR"): open(os.environ["BMC_LOST_DIR"] + "/new", "w").write('{"locked": false, "erasing": false, "message": ""}'); os.replace(os.environ["BMC_LOST_DIR"] + "/new", os.environ["BMC_LOST_DIR"] + "/lost.json")
        self.reply(204, b"")

    def auth(self, query, q):
        if "grant_type=password" in query:
            who = q.get("email", "").split("@")[0]
            if q.get("password") != "right-password" or who not in ("sam", "viewer"):
                return self.reply(400, {"error_code": "invalid_credentials"})
            return self.reply(200, {"access_token": f"h.{who}.s", "refresh_token": who, "expires_in": 3600, "user": {"id": IDS[who]}})
        if "grant_type=refresh_token" in query:
            return self.reply(200, {"access_token": f"h.{q['refresh_token']}.s", "refresh_token": q["refresh_token"], "expires_in": 3600})
        self.reply(200, {})

    def art(self, path):
        folder = os.environ.get("ART", ""); file = os.path.join(folder, os.path.basename(path))
        if os.path.basename(path) in KEPT: return self.reply(200, KEPT[os.path.basename(path)], "image/jpeg")
        if not folder or not os.path.isfile(file): return self.reply(404, {})
        with open(file, "rb") as f: self.reply(200, f.read(), "image/jpeg")

    def table(self, verb, name, q, body):
        rows = T[name]; key = "title_id" if name == "premieres" else "user_id" if name == "chat_timeouts" else "key" if name == "home_rows" else "word" if name == "chat_blocked_words" else "id"
        def fits(r):
            for k, v in q.items():
                op, _, want = v.partition(".")
                if op == "eq" and str(r.get(k)) != want or op == "gte" and str(r.get(k)) < want: return False
            return True
        if verb == "GET":
            out = [r for r in rows if fits(r)]
            if q.get("order") == "number.desc": out = sorted(out, key=lambda r: -r["number"])
            return self.reply(200, out[:int(q.get("limit", 999))])
        if verb == "POST":
            made = []
            for b in body if isinstance(body, list) else [body]:
                old = next((r for r in rows if b.get(key) is not None and r.get(key) == b[key]), None)
                if old is None:
                    old = json.loads(json.dumps(rows[0])) if rows else {}
                    old.update({k: ([] if isinstance(v, list) else None if v is None or k.endswith(("_url", "_key", "_at", "_path")) else type(v)()) for k, v in old.items()}, id=str(uuid.uuid4()), created_at=at(0), updated_at=at(0)); rows.insert(0, old)
                old.update(b); made.append(old)
            return self.reply(201, made)
        hit = [r for r in rows if fits(r)]
        for r in hit:
            if verb == "PATCH": r.update(body)
            else: rows.remove(r)
        self.reply(200, hit)

    def library(self, verb, q, body, raw):
        if verb == "GET": return self.reply(200, dict(files=FILES, trash=TRASH))
        if verb == "PUT":
            up = q.get("upload") or uuid.uuid4().hex; key = q.get("key") or q["name"]
            SENT.setdefault(up, dict(name=key, size=int(q["size"])))
            return self.reply(200, dict(offset=int(q["offset"]) + len(raw), upload=up, key=key, part=dict(partNumber=int(q["offset"]) // 10485760 + 1, etag="x")))
        if verb == "POST": FILES.insert(0, dict(SENT.pop(body["upload"]), modified=int(NOW.timestamp() * 1000), locked=False))
        if verb == "PATCH":
            for f in [f for f in TRASH if f["name"] == body["name"]]: TRASH.remove(f); FILES.append(f)
        if verb == "DELETE":
            for f in [f for f in FILES if f["name"] == q.get("name")]: FILES.remove(f); TRASH.append(f)
        self.reply(200, {})

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = do_HEAD = handle_any
    def log_message(self, *a):
        if os.environ.get("SAY"): print(*a, file=sys.stderr, flush=True)


http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Bmc).serve_forever()
