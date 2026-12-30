"""Who may lock and erase, checked against the real SQL file. Needs root and postgresql."""
import json, sys, pathlib
import pytest
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from database import ALEX, SAM, VIEWER, Database, Refused, print_

ID = "11111111-1111-4111-8111-111111111111"
KEY = "k" * 43


@pytest.fixture(scope="module")
def server():
    d = Database()
    yield d
    d.close()


@pytest.fixture
def db(server):
    server.sql("truncate public.os_laptops, public.admin_log cascade")
    server.call(SAM, "os_laptop_join", laptop=ID, new_print=print_(KEY), new_name="Sam’s laptop", new_model="Gateway", new_kind="laptop", new_version="0.2.0")
    return server


def check(db, key=KEY, **more):
    return json.loads(db.call(None, "os_laptop_check", laptop=ID, key=key, **more))


def erase(db, who=ALEX, name="Sam’s laptop"):
    ticket = db.call(who, "os_laptop_erase_ask", laptop=ID)
    db.call(who, "os_laptop_erase", laptop=ID, ticket=ticket, typed_name=name)


def test_a_new_laptop_has_nothing_to_do(db):
    c = check(db)
    assert c.pop("no") > 1_700_000_000
    assert c == {"known": True, "laptop": ID, "state": "fine", "message": ""}


def test_a_wrong_key_learns_and_changes_nothing(db):
    assert check(db, key="x" * 43) == {"known": False}
    assert db.sql("select last_seen is null from public.os_laptops") == "t"


def test_locking_reaches_the_laptop_and_is_logged(db):
    db.call(ALEX, "os_laptop_lock", laptop=ID, new_message="Please call us")
    c = check(db)
    assert (c["state"], c["message"]) == ("lock", "Please call us")
    check(db, done_no=c["no"], done="locked")
    assert db.sql("select did from public.os_laptops") == "locked"
    assert "locked" in db.sql("select name from public.admin_log")


def test_unlocking_needs_the_password_again(db):
    db.call(ALEX, "os_laptop_lock", laptop=ID, new_message="")
    with pytest.raises(Refused, match="password again"):
        db.call(ALEX, "os_laptop_release", laptop=ID, typed=700)
    db.call(ALEX, "os_laptop_release", laptop=ID)
    assert check(db)["state"] == "fine"


def test_erasing_takes_both_confirmations(db):
    with pytest.raises(Refused, match="password again"):
        db.call(ALEX, "os_laptop_erase_ask", laptop=ID, typed=700)
    with pytest.raises(Refused, match="Start again"):
        db.call(ALEX, "os_laptop_erase", laptop=ID, ticket="nope", typed_name="Sam’s laptop")
    with pytest.raises(Refused, match="Start again"):
        db.call(ALEX, "os_laptop_erase", laptop=ID, ticket=None, typed_name="Sam’s laptop")
    ticket = db.call(ALEX, "os_laptop_erase_ask", laptop=ID)
    with pytest.raises(Refused, match="name"):
        db.call(ALEX, "os_laptop_erase", laptop=ID, ticket=ticket, typed_name="Another laptop")
    with pytest.raises(Refused, match="Start again"):
        db.call(SAM, "os_laptop_erase", laptop=ID, ticket=ticket, typed_name="Sam’s laptop")
    with pytest.raises(Refused, match="password again"):
        db.call(ALEX, "os_laptop_erase", laptop=ID, ticket=ticket, typed_name="Sam’s laptop", typed=700)
    assert check(db)["state"] == "fine"
    db.call(ALEX, "os_laptop_erase", laptop=ID, ticket=ticket, typed_name="sam's laptop ")      # keyboards type a straight apostrophe
    assert check(db)["state"] == "erase"


def test_an_old_ticket_is_worth_nothing(db):
    ticket = db.call(ALEX, "os_laptop_erase_ask", laptop=ID)
    db.sql("update public.os_laptops set ticket_until = now() - interval '1 second'")
    with pytest.raises(Refused, match="Start again"):
        db.call(ALEX, "os_laptop_erase", laptop=ID, ticket=ticket, typed_name="Sam’s laptop")


def test_an_erase_can_be_called_off_until_it_starts(db):
    erase(db)
    db.call(SAM, "os_laptop_release", laptop=ID)
    assert check(db)["state"] == "fine"
    erase(db)
    check(db, done_no=check(db)["no"], done="erasing")
    with pytest.raises(Refused, match="already started"):
        db.call(SAM, "os_laptop_release", laptop=ID)
    with pytest.raises(Refused):
        db.call(SAM, "os_laptop_lock", laptop=ID, new_message="")
    check(db, done_no=check(db)["no"], done="erased")
    check(db, done_no=check(db)["no"], done="erasing")
    assert db.sql("select did from public.os_laptops") == "erased"


def test_an_answer_to_an_older_order_does_not_count(db):
    db.call(ALEX, "os_laptop_lock", laptop=ID, new_message="")
    old = check(db)["no"]
    erase(db)
    check(db, done_no=old, done="erased")
    assert db.sql("select did from public.os_laptops") == ""


def test_viewers_and_strangers_get_nowhere(db):
    for who in (VIEWER, None):
        for name, args in (("os_laptop_lock", {"new_message": ""}), ("os_laptop_release", {}), ("os_laptop_erase_ask", {}), ("os_laptop_forget", {}),
                           ("os_laptop_erase", {"ticket": "x", "typed_name": "x"}), ("os_laptop_rename", {"new_name": "x"})):
            with pytest.raises(Refused, match="founder|permission denied"):
                db.call(who, name, laptop=ID, **args)
    assert db.as_(VIEWER, "select count(*) from (select id from public.os_laptops) x") == "0"
    with pytest.raises(Refused, match="permission denied"):
        db.as_(None, "select id from public.os_laptops")


def test_founders_cannot_read_keys_or_write_past_the_rules(db):
    assert db.as_(SAM, "select name from public.os_laptops") == "Sam’s laptop"
    for sql in ("select key_print from public.os_laptops", "select ticket_print from public.os_laptops", "update public.os_laptops set state = 'erase'", "delete from public.os_laptops",
                "insert into public.os_laptops (id, name, kind, key_print) values (gen_random_uuid(), 'x', 'usb', repeat('a', 64))"):
        with pytest.raises(Refused, match="permission denied"):
            db.as_(SAM, sql)


def test_nobody_can_take_over_a_known_laptop(db):
    with pytest.raises(Refused, match="another key"):
        db.call(ALEX, "os_laptop_join", laptop=ID, new_print=print_("other"), new_name="x", new_model="", new_kind="laptop", new_version="")


def test_joining_again_keeps_the_name_and_a_waiting_order(db):
    db.call(ALEX, "os_laptop_lock", laptop=ID, new_message="")
    db.call(ALEX, "os_laptop_rename", laptop=ID, new_name="Studio laptop")
    db.call(SAM, "os_laptop_join", laptop=ID, new_print=print_(KEY), new_name="x", new_model="y", new_kind="laptop", new_version="0.3.0")
    assert db.sql("select name, state, version from public.os_laptops") == "Studio laptop|lock|0.3.0"


def test_only_a_free_or_erased_laptop_leaves_the_list(db):
    db.call(ALEX, "os_laptop_lock", laptop=ID, new_message="")
    with pytest.raises(Refused, match="Unlock it first"):
        db.call(ALEX, "os_laptop_forget", laptop=ID)
    db.call(ALEX, "os_laptop_release", laptop=ID)
    db.call(ALEX, "os_laptop_forget", laptop=ID)
    assert check(db) == {"known": False}


def test_the_file_can_be_taken_out_again(server):
    undo = [l[2:].strip() for l in (pathlib.Path(__file__).resolve().parents[2] / "services/bmcplus-tv/lost_laptops.sql").read_text().split("To take it out again:")[1].splitlines() if l.startswith("--")]
    server.sql("begin; " + " ".join(undo) + " rollback;")
