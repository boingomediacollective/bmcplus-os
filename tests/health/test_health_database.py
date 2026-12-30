"""Who may send and read health and crash reports, checked against the real SQL file. Needs root and postgresql."""
import json, sys, pathlib, time
import pytest
sys.path.insert(0, str(pathlib.Path(__file__).parents[1] / "lost"))
from database import ALEX, SAM, VIEWER, Database, Refused, print_, text

ID, OTHER = (f"{n * 8}-1111-4111-8111-111111111111" for n in "12")
KEY = "k" * 43
CRASH = {"id": "a" * 32, "kind": "program", "program": "bmc-shell", "what": "SIGSEGV", "trace": "main (bmc-shell)", "version": "0.2.0", "times": 1, "first": 1_800_000, "last": 1_800_000}


@pytest.fixture(scope="module")
def server():
    d = Database("laptop_health")
    yield d
    d.close()


@pytest.fixture
def db(server):
    server.sql("truncate public.os_laptops, public.admin_log cascade")
    for i, k in ((ID, KEY), (OTHER, "o" * 43)):
        server.call(SAM, "os_laptop_join", laptop=i, new_print=print_(k), new_name="Laptop", new_model="Gateway", new_kind="laptop", new_version="0.2.0")
    return server


def send(db, crashes=(), facts=None, key=KEY, laptop=ID):
    now = int(time.time())
    crashes = [c | {"first": now - 9, "last": c["last"] if c["last"] > 1_800_000 else now} for c in crashes]
    return json.loads(db.as_(None, f"select public.os_laptop_report({text(laptop)}, {text(key)}, {text(json.dumps(facts))}, {text(json.dumps(crashes))})"))


def rows(db, who=SAM):
    return json.loads(db.as_(who, "select coalesce(json_agg(c), '[]') from public.os_crashes c"))


def test_health_and_reports_arrive_and_the_same_crash_counts_up(db):
    assert send(db, [CRASH], {"heat": {"now": 50}}) == {"known": True}
    send(db, [CRASH | {"times": 4}], {"heat": {"now": 60}})
    [r] = rows(db)
    assert (r["program"], r["times"], r["done_at"]) == ("bmc-shell", 4, None)
    assert db.as_(SAM, "select facts from public.os_health") == '{"heat": {"now": 60}}'


def test_reports_without_health_leave_the_health_alone(db):
    send(db, [], {"heat": {"now": 50}})
    send(db, [CRASH], None)
    assert db.as_(SAM, "select facts from public.os_health") == '{"heat": {"now": 50}}'


def test_a_wrong_key_changes_nothing(db):
    assert send(db, [CRASH], {}, key="x" * 43) == {"known": False}
    assert send(db, [CRASH], {}, laptop=OTHER) == {"known": False}
    assert rows(db) == [] and db.sql("select count(*) from public.os_health") == "0"


def test_only_founders_read(db):
    send(db, [CRASH], {"a": 1})
    assert rows(db, VIEWER) == [] and db.as_(VIEWER, "select count(*) from public.os_health") == "0"
    for table in ("os_crashes", "os_health"):
        with pytest.raises(Refused, match="permission denied"):
            db.as_(None, f"select * from public.{table}")


def test_nobody_writes_directly(db):
    send(db, [CRASH], {"a": 1})
    for sql in ("delete from public.os_crashes", "update public.os_health set facts = '{}'", "update public.os_crashes set times = 9"):
        with pytest.raises(Refused, match="permission denied"):
            db.as_(SAM, sql)


def test_sorting_one_and_it_coming_back(db):
    send(db, [CRASH])
    db.call(ALEX, "os_crash_done", laptop=ID, crash="a" * 32, done="true")
    assert rows(db)[0]["done_by"] == ALEX
    send(db, [CRASH])                          # the same news again is not a new crash
    assert rows(db)[0]["done_at"]
    send(db, [CRASH | {"times": 2}])
    assert rows(db)[0]["done_at"] is None and rows(db)[0]["done_by"] is None
    with pytest.raises(Refused, match="Only a founder"):
        db.call(VIEWER, "os_crash_done", laptop=ID, crash="a" * 32, done="true")
    with pytest.raises(Refused, match="permission denied"):
        db.call(None, "os_crash_done", laptop=ID, crash="a" * 32, done="true")
    with pytest.raises(Refused, match="no longer there"):
        db.call(SAM, "os_crash_done", laptop=ID, crash="b" * 32, done="true")


def test_too_much_is_refused_or_cut(db):
    with pytest.raises(Refused, match="too big"):
        send(db, [], {"a": "x" * 5000})
    with pytest.raises(Refused, match="too big"):
        send(db, [CRASH | {"id": f"{n:032x}"} for n in range(21)])
    send(db, [CRASH | {"trace": "y" * 4000, "program": "z" * 99}])
    assert len(rows(db)[0]["trace"]) == 2000 and len(rows(db)[0]["program"]) == 60


def test_only_the_newest_hundred_stay_and_other_laptops_keep_theirs(db):
    send(db, [CRASH], laptop=OTHER, key="o" * 43)
    now = int(time.time())
    for start in range(0, 120, 20):
        send(db, [CRASH | {"id": f"{n:032x}", "last": now - 1000 + n} for n in range(start, start + 20)])
    mine = [r["id"] for r in rows(db) if r["laptop"] == ID]
    assert len(mine) == 100 and f"{119:032x}" in mine and f"{19:032x}" not in mine
    assert len(rows(db)) == 101


def test_a_time_in_the_future_becomes_now(db):
    send(db, [CRASH | {"last": 4_000_000_000}])
    assert db.sql("select last_at <= now() from public.os_crashes") == "t"


def test_taking_a_laptop_off_the_list_takes_its_reports_too(db):
    send(db, [CRASH], {"a": 1})
    db.call(SAM, "os_laptop_forget", laptop=ID)
    assert rows(db) == [] and db.sql("select count(*) from public.os_health") == "0"


def test_the_file_can_be_taken_out_again(server):
    undo = [l[2:].strip() for l in (pathlib.Path(__file__).resolve().parents[2] / "services/bmcplus-tv/laptop_health.sql").read_text().split("To take it out again:")[1].splitlines() if l.startswith("--")]
    server.sql("begin; " + " ".join(undo) + " rollback;")
