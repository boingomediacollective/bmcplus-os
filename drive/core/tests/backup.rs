use bmc_drive_core::{backup, names::Rel, store::{Store, Who}};
use std::{fs, path::Path, sync::atomic::AtomicBool, time::{Duration, SystemTime}};

const NO: AtomicBool = AtomicBool::new(false);

fn tree(p: &Path) -> Vec<(String, String)> {
    fn go(p: &Path, top: &Path, out: &mut Vec<(String, String)>) {
        for e in fs::read_dir(p).unwrap().flatten() {
            let name = e.path().strip_prefix(top).unwrap().to_str().unwrap().replace('\\', "/");
            if e.path().is_dir() { out.push((name, "/".into())); go(&e.path(), top, out) } else { out.push((name, fs::read_to_string(e.path()).unwrap())) }
        }
    }
    let mut v = vec![];
    go(p, p, &mut v);
    v.sort();
    v
}
fn older(b: &Path) -> Vec<(String, String)> {
    let days: Vec<_> = fs::read_dir(b.join("Older")).unwrap().flatten().collect();
    days.iter().flat_map(|d| tree(&d.path())).filter(|x| x.1 != "/").collect()
}

#[test]
fn copies_and_keeps_what_it_replaces() {
    let t = tempfile::tempdir().unwrap();
    let shared = Store::create(&t.path().join("E")).unwrap();
    let id = Store::identify(&shared).unwrap();
    let b = backup::create(&t.path().join("F"), &id).unwrap();
    let f = shared.join("Files");
    fs::create_dir_all(f.join("Film/Rushes")).unwrap();
    fs::write(f.join("Film/cut.txt"), "one").unwrap();
    fs::write(f.join("gone.txt"), "gone").unwrap();
    assert_eq!(backup::copy(&shared, &id, &b, &NO).unwrap().copied, 2);
    assert_eq!(tree(&b.join("Files")), tree(&f));
    assert_eq!(backup::copy(&shared, &id, &b, &NO).unwrap().copied, 0);

    fs::write(f.join("Film/cut.txt"), "two!").unwrap();
    fs::remove_file(f.join("gone.txt")).unwrap();
    fs::create_dir(f.join("gone.txt")).unwrap(); // a folder where a file was
    backup::copy(&shared, &id, &b, &NO).unwrap();
    assert_eq!(tree(&b.join("Files")), tree(&f));
    let mut o = older(&b);
    o.sort();
    assert_eq!(o, [("Film/cut.txt".into(), "one".into()), ("gone.txt".into(), "gone".into())]);
    fs::write(f.join("Film/cut.txt"), "three").unwrap();
    backup::copy(&shared, &id, &b, &NO).unwrap();
    assert!(older(&b).contains(&("Film/cut (2).txt".into(), "two!".into())));

    // Thirty days on, the old ones go.
    let day = fs::read_dir(b.join("Older")).unwrap().next().unwrap().unwrap().path();
    fs::rename(day, b.join("Older/2020-01-01")).unwrap();
    backup::copy(&shared, &id, &b, &NO).unwrap();
    assert!(older(&b).is_empty());
}

#[test]
fn a_missing_drive_never_looks_like_deleting_everything() {
    let t = tempfile::tempdir().unwrap();
    let shared = Store::create(&t.path().join("E")).unwrap();
    let id = Store::identify(&shared).unwrap();
    let b = backup::create(&t.path().join("F"), &id).unwrap();
    fs::write(shared.join("Files/a"), "a").unwrap();
    backup::copy(&shared, &id, &b, &NO).unwrap();
    fs::remove_dir_all(&shared).unwrap();
    assert!(backup::copy(&shared, &id, &b, &NO).is_err());
    let other = Store::create(&t.path().join("E")).unwrap(); // another drive with the same letter
    assert!(backup::copy(&other, &id, &b, &NO).is_err());
    assert!(backup::copy(&other, &Store::identify(&other).unwrap(), &b, &NO).is_err());
    assert_eq!(tree(&b.join("Files")), [("a".into(), "a".into())]);
    assert!(backup::create(&t.path().join("F"), "another").is_err());
}

#[cfg(unix)]
#[test]
fn links_lead_nowhere() {
    let t = tempfile::tempdir().unwrap();
    let shared = Store::create(&t.path().join("E")).unwrap();
    let id = Store::identify(&shared).unwrap();
    let b = backup::create(&t.path().join("F"), &id).unwrap();
    fs::write(t.path().join("secret"), "no").unwrap();
    std::os::unix::fs::symlink(t.path().join("secret"), shared.join("Files/s")).unwrap();
    std::os::unix::fs::symlink(t.path(), shared.join("Files/up")).unwrap();
    assert_eq!(backup::copy(&shared, &id, &b, &NO).unwrap().copied, 0);
    assert!(tree(&b.join("Files")).is_empty());
    fs::remove_dir(b.join("Files")).unwrap();
    std::os::unix::fs::symlink(t.path(), b.join("Files")).unwrap();
    assert!(backup::copy(&shared, &id, &b, &NO).is_err());
}

#[test]
fn full_drives_and_stopping() {
    let t = tempfile::tempdir().unwrap();
    let shared = Store::create(&t.path().join("E")).unwrap();
    let id = Store::identify(&shared).unwrap();
    let b = backup::create(&t.path().join("F"), &id).unwrap();
    fs::write(shared.join("Files/a"), "a").unwrap();
    let r = backup::copy_with(&shared, &id, &b, &NO, u64::MAX / 2).unwrap();
    assert!(r.full && r.copied == 0);
    assert_eq!(backup::copy(&shared, &id, &b, &AtomicBool::new(true)).unwrap_err().kind(), std::io::ErrorKind::Interrupted);
}

#[test]
fn fills_a_new_drive() {
    let t = tempfile::tempdir().unwrap();
    let shared = Store::create(&t.path().join("E")).unwrap();
    let id = Store::identify(&shared).unwrap();
    let b = backup::create(&t.path().join("F"), &id).unwrap();
    let old = SystemTime::now() - Duration::from_secs(86400 * 40);
    fs::create_dir(shared.join("Files/Film")).unwrap();
    fs::write(shared.join("Files/Film/a"), "a").unwrap();
    fs::File::options().write(true).open(shared.join("Files/Film/a")).unwrap().set_modified(old).unwrap();
    backup::copy(&shared, &id, &b, &NO).unwrap();
    let new = backup::fill_later(&t.path().join("G"), &b).unwrap();
    assert!(backup::waiting(&new));
    backup::fill(&new, &id, &b, &NO).unwrap();
    assert!(!backup::waiting(&new));
    let s = Store::open(&new, &id, |_| {}).unwrap();
    let e = s.stat(&Rel::parse("Film/a").unwrap()).unwrap();
    assert!((e.changed - old.duration_since(SystemTime::UNIX_EPOCH).unwrap().as_millis() as i64).abs() < 2000);
}

#[test]
fn projects_follow_moves_and_deletes() {
    let t = tempfile::tempdir().unwrap();
    let shared = Store::create(t.path()).unwrap();
    let id = Store::identify(&shared).unwrap();
    let r = |s: &str| Rel::parse(s).unwrap();
    let who = Who { laptop: "l".into(), person: "Sam".into() };
    {
        let s = Store::open(&shared, &id, |_| {}).unwrap();
        assert!(s.set_project(&r("Film"), true).is_err());
        for d in ["Film", "Film/One", "Other"] { s.make_folder(&r(d)).unwrap(); }
        s.set_project(&r("Film/One"), true).unwrap();
        s.move_to(&who, &r("Film"), &r("Movies"), false, None).unwrap();
    }
    let s = Store::open(&shared, &id, |_| {}).unwrap();
    assert_eq!(s.projects(), (id.clone(), vec!["Movies/One".to_string()]));
    s.delete(&who, &r("Movies"), false).unwrap();
    assert!(s.projects().1.is_empty());
}
