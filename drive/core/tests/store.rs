use bmc_drive_core::{
    names::Rel,
    proto::{Event, Fault},
    store::{Store, Who},
};
use std::{fs, path::PathBuf, sync::{Arc, Mutex}};

struct Pc {
    _tmp: tempfile::TempDir,
    drive: PathBuf,
    place: PathBuf,
    id: String,
    s: Store,
    told: Arc<Mutex<Vec<Event>>>,
}
fn pc() -> Pc {
    let tmp = tempfile::tempdir().unwrap();
    let drive = tmp.path().join("E");
    fs::create_dir(&drive).unwrap();
    fs::write(drive.join("secret.txt"), "outside").unwrap();
    let place = Store::create(&drive).unwrap();
    let id = Store::identify(&place).unwrap();
    let told = Arc::new(Mutex::new(vec![]));
    let t = told.clone();
    let s = Store::open_with(&place, &id, 0, move |e| t.lock().unwrap().push(e)).unwrap();
    Pc { _tmp: tmp, drive, place, id, s, told }
}
fn who(n: &str) -> Who {
    Who { laptop: format!("{n}-laptop"), person: n.into() }
}
fn p(s: &str) -> Rel {
    Rel::parse(s).unwrap()
}
impl Pc {
    fn save(&self, w: &Who, path: &str, text: &str, base: Option<&str>) -> Result<(Rel, String, bool), Fault> {
        let id = self.s.begin(w, &p(path), false)?;
        self.s.write(w, &id, 0, text.as_bytes())?;
        self.s.commit(w, &id, &p(path), base, None).map(|(r, e, c)| (r, e.version, c))
    }
    fn text(&self, path: &str) -> String {
        let v = self.s.stat(&p(path)).unwrap().version;
        String::from_utf8(self.s.read(&p(path), &v, 0, 1 << 20).unwrap()).unwrap()
    }
    fn names(&self, path: &str) -> Vec<String> {
        let mut n: Vec<_> = self.s.list(&p(path)).unwrap().into_iter().map(|e| e.name).collect();
        n.sort();
        n
    }
}

#[test]
fn make_folders_upload_and_read_back() {
    let c = pc();
    let m = who("Malakai");
    c.s.make_folder(&p("Film")).unwrap();
    assert_eq!(c.s.make_folder(&p("Film")), Err(Fault::Exists));
    assert_eq!(c.s.make_folder(&p("No/Where")), Err(Fault::NotFound));
    let (at, v, clash) = c.save(&m, "Film/a.txt", "hello", None).unwrap();
    assert_eq!((at.as_str(), clash), ("Film/a.txt", false));
    assert_eq!(c.text("Film/a.txt"), "hello");
    assert_eq!(c.s.read(&p("Film/a.txt"), &v, 1, 3).unwrap(), b"ell");
    assert_eq!(c.s.read(&p("Film/a.txt"), &v, 99, 3).unwrap(), b"");
    assert_eq!(c.s.read(&p("Film/a.txt"), "old", 0, 3), Err(Fault::Changed));
    assert_eq!(c.s.list(&p("Film/a.txt")), Err(Fault::NotFolder));
    assert!(c.told.lock().unwrap().contains(&Event::Changed { folder: "Film".into() }));
}

#[test]
fn an_unfinished_upload_never_shows() {
    let c = pc();
    let m = who("Malakai");
    let id = c.s.begin(&m, &p("big.mov"), false).unwrap();
    c.s.write(&m, &id, 0, &[7; 1000]).unwrap();
    assert!(c.names("").is_empty());
    assert_eq!(c.s.read_stage(&m, &id, 10, 5).unwrap(), [7; 5]);
    // Nobody else can touch it, or tell that it exists.
    let s = who("Sam");
    assert_eq!(c.s.write(&s, &id, 0, b"x"), Err(Fault::NotFound));
    assert_eq!(c.s.read_stage(&s, &id, 0, 5), Err(Fault::NotFound));
    assert_eq!(c.s.commit(&s, &id, &p("x"), None, None).unwrap_err(), Fault::NotFound);
    assert_eq!(c.s.abort(&s, &id), Err(Fault::NotFound));
    assert_eq!(c.s.write(&m, "../../secret.txt", 0, b"x"), Err(Fault::NotFound));
    c.s.abort(&m, &id).unwrap();
    assert_eq!(fs::read_dir(c.place.join("System/Uploads")).unwrap().count(), 0);
}

#[test]
fn two_people_one_file_keeps_both() {
    let c = pc();
    let (m, s) = (who("Malakai"), who("Sam"));
    let (_, v1, _) = c.save(&m, "Script.docx", "one", None).unwrap();
    let (_, _, clash) = c.save(&m, "Script.docx", "two by M", Some(&v1)).unwrap();
    assert!(!clash);
    let (at, _, clash) = c.save(&s, "Script.docx", "two by S", Some(&v1)).unwrap();
    assert!(clash);
    assert_eq!(at.as_str(), "Script (Sam’s version).docx");
    assert_eq!(c.text("Script.docx"), "two by M");
    assert_eq!(c.text("Script (Sam’s version).docx"), "two by S");
    assert!(c.told.lock().unwrap().iter().any(|e| matches!(e, Event::Clash { by, .. } if by == "Sam")));
    let (at, ..) = c.save(&s, "Script.docx", "again", Some(&v1)).unwrap();
    assert_eq!(at.as_str(), "Script (Sam’s version 2).docx");
    // Same length, same time: still told apart.
    let old = c.s.stat(&p("Script.docx")).unwrap();
    let id = c.s.begin(&s, &p("Script.docx"), false).unwrap();
    c.s.write(&s, &id, 0, b"TWO BY m").unwrap();
    c.s.commit(&s, &id, &p("Script.docx"), Some(&old.version), Some(old.changed)).unwrap();
    assert_ne!(c.s.stat(&p("Script.docx")).unwrap().version, old.version);
}

#[test]
fn replacing_someone_elses_version_keeps_theirs_in_the_trash() {
    let c = pc();
    let (m, s) = (who("Malakai"), who("Sam"));
    let (_, v, _) = c.save(&m, "a.txt", "by M", None).unwrap();
    let (_, v, _) = c.save(&m, "a.txt", "by M 2", Some(&v)).unwrap();
    assert!(c.s.trash().unwrap().is_empty(), "your own saves don't fill the trash");
    c.save(&s, "a.txt", "by S", Some(&v)).unwrap();
    let t = c.s.trash().unwrap();
    assert_eq!((t.len(), t[0].replaced, t[0].by.as_str()), (1, true, "Sam"));
    c.s.put_back(&t[0].id).unwrap();
    assert_eq!(c.text("a (put back).txt"), "by M 2");
}

#[test]
fn delete_and_put_back() {
    let c = pc();
    let m = who("Malakai");
    c.s.make_folder(&p("Film")).unwrap();
    c.s.make_folder(&p("Film/Cut")).unwrap();
    c.save(&m, "Film/Cut/a.txt", "x", None).unwrap();
    assert_eq!(c.s.delete(&m, &p("Film"), true), Err(Fault::NotEmpty));
    assert_eq!(c.s.delete(&m, &p(""), false), Err(Fault::BadName));
    c.s.delete(&m, &p("Film"), false).unwrap();
    assert!(c.names("").is_empty());
    let t = c.s.trash().unwrap();
    assert_eq!((t.len(), t[0].name.as_str(), t[0].size, t[0].folder), (1, "Film", 1, true));
    for bad in ["", "..", "../Uploads", "x"] {
        assert_eq!(c.s.put_back(bad), Err(Fault::NotFound));
    }
    c.s.put_back(&t[0].id).unwrap();
    assert_eq!(c.text("Film/Cut/a.txt"), "x");
    assert!(c.s.trash().unwrap().is_empty());
    // Its folder is gone too: made again.
    c.s.delete(&m, &p("Film/Cut/a.txt"), false).unwrap();
    c.s.delete(&m, &p("Film/Cut"), true).unwrap();
    let t = c.s.trash().unwrap();
    assert_eq!(t.len(), 1, "empty folders don't fill the trash");
    c.s.put_back(&t[0].id).unwrap();
    assert_eq!(c.text("Film/Cut/a.txt"), "x");
}

#[test]
fn trash_goes_after_30_days_only() {
    let c = pc();
    let m = who("Malakai");
    for n in ["old.txt", "new.txt"] {
        c.save(&m, n, "x", None).unwrap();
        c.s.delete(&m, &p(n), false).unwrap();
    }
    let old = c.s.trash().unwrap().into_iter().find(|b| b.name == "old.txt").unwrap();
    let label = c.place.join("System/Trash").join(&old.id).join("label.json");
    let aged = fs::read_to_string(&label).unwrap().replace(&old.when.to_string(), &(old.when - 31 * 86_400_000).to_string());
    fs::write(&label, aged).unwrap();
    c.s.tidy();
    assert_eq!(c.s.trash().unwrap().iter().map(|b| b.name.as_str()).collect::<Vec<_>>(), ["new.txt"]);
    c.s.empty_trash().unwrap();
    assert!(c.s.trash().unwrap().is_empty());
}

#[test]
fn moving() {
    let c = pc();
    let (m, s) = (who("Malakai"), who("Sam"));
    c.s.make_folder(&p("A")).unwrap();
    c.s.make_folder(&p("B")).unwrap();
    let (_, v, _) = c.save(&m, "A/x.txt", "x", None).unwrap();
    assert_eq!(c.s.move_to(&m, &p("A"), &p("A/B"), false, None).unwrap_err(), Fault::BadName);
    assert_eq!(c.s.move_to(&m, &p("A"), &p("B"), false, None).unwrap_err(), Fault::Exists);
    c.s.move_to(&m, &p("A"), &p("B"), true, None).unwrap();
    assert_eq!(c.names(""), ["B"]);
    assert_eq!(c.s.stat(&p("B/x.txt")).unwrap().version, v, "moving isn't changing");
    // How many programs save: write beside it, then swap.
    c.save(&s, "B/x.txt", "newer by S", Some(&v)).unwrap();
    c.save(&m, "B/x.tmp", "by M", None).unwrap();
    let (at, _, clash) = c.s.move_to(&m, &p("B/x.tmp"), &p("B/x.txt"), true, Some(&v)).unwrap();
    assert_eq!((at.as_str(), clash), ("B/x (Malakai’s version).txt", true));
    assert_eq!(c.text("B/x.txt"), "newer by S");
    // Not knowing what was there keeps it in the trash.
    let before = c.s.trash().unwrap().len();
    c.save(&s, "B/y.tmp", "y", None).unwrap();
    c.s.move_to(&s, &p("B/y.tmp"), &p("B/x.txt"), true, None).unwrap();
    assert_eq!(c.s.trash().unwrap().len(), before + 1);
}

#[test]
fn notes_survive_a_restart_and_uploads_dont() {
    let c = pc();
    let m = who("Malakai");
    let (_, v, _) = c.save(&m, "a.txt", "x", None).unwrap();
    c.s.begin(&m, &p("b.txt"), false).unwrap();
    let Pc { s, place, id, _tmp, .. } = c;
    drop(s);
    let s = Store::open_with(&place, &id, 0, |_| {}).unwrap();
    assert_eq!(s.stat(&p("a.txt")).unwrap().version, v);
    assert_eq!(fs::read_dir(place.join("System/Uploads")).unwrap().count(), 0);
}

#[test]
fn full_drive_and_limits() {
    let c = pc();
    let m = who("Malakai");
    let id = c.s.begin(&m, &p("a"), false).unwrap();
    assert_eq!(c.s.resize(&m, &id, 1 << 60), Err(Fault::Full));
    assert_eq!(c.s.write(&m, &id, u64::MAX - 1, b"abc"), Err(Fault::TooMuch));
    assert_eq!(c.s.write(&m, &id, 1 << 60, b"abc"), Err(Fault::Full));
    assert_eq!(c.s.write(&m, &id, 0, &vec![0; (1 << 20) + 1]), Err(Fault::TooMuch));
    c.s.resize(&m, &id, 10).unwrap();
    for _ in 1..64 {
        c.s.begin(&m, &p("a"), false).unwrap();
    }
    assert_eq!(c.s.begin(&m, &p("a"), false), Err(Fault::TooMuch));
    assert!(c.s.begin(&who("Sam"), &p("a"), false).is_ok());
}

#[test]
fn another_drive_or_none_is_never_used() {
    let c = pc();
    assert_eq!(Store::open(&c.place, "someone else's", |_| {}).err(), Some(Fault::DriveGone));
    #[cfg(unix)] // Windows won't move a folder in use
    {
        fs::rename(&c.drive, c.drive.with_file_name("unplugged")).unwrap();
        assert_eq!(c.s.stat(&p("a")), Err(Fault::DriveGone));
        assert!(!c.drive.exists(), "never made again by itself");
    }
}

/// Anyone at the PC can make these without being an administrator.
#[cfg(windows)]
#[test]
fn junctions_lead_nowhere() {
    let c = pc();
    let m = who("Malakai");
    let files = c.place.join("Files");
    c.s.make_folder(&p("real")).unwrap();
    for (name, to) in [("out", c.drive.clone()), ("sys", c.place.join("System")), ("real\\win", "C:\\Windows".into())] {
        assert!(std::process::Command::new("cmd").args(["/c", "mklink", "/J"]).arg(files.join(name)).arg(to).status().unwrap().success());
    }
    assert_eq!(c.names(""), ["real"]);
    assert!(c.names("real").is_empty());
    for bad in ["out", "out/secret.txt", "sys", "sys/drive.json", "real/win", "real/win/win.ini"] {
        let b = p(bad);
        assert_eq!(c.s.stat(&b), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.list(&b), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.read(&b, "", 0, 9), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.begin(&m, &b, true), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.delete(&m, &b, false), Err(Fault::NotFound), "{bad}");
    }
}

#[cfg(unix)]
#[test]
fn links_lead_nowhere() {
    use std::os::unix::fs::symlink;
    let c = pc();
    let m = who("Malakai");
    let files = c.place.join("Files");
    c.s.make_folder(&p("real")).unwrap();
    c.save(&m, "real/a.txt", "x", None).unwrap();
    symlink(&c.drive, files.join("out")).unwrap();
    symlink(c.drive.join("secret.txt"), files.join("secret")).unwrap();
    symlink("../System", files.join("sys")).unwrap();
    symlink("real", files.join("inside")).unwrap();
    symlink("/etc", files.join("real/etc")).unwrap();
    assert_eq!(c.names(""), ["real"]);
    assert_eq!(c.names("real"), ["a.txt"]);
    for bad in ["out", "out/secret.txt", "secret", "sys", "sys/drive.json", "inside", "inside/a.txt", "real/etc", "real/etc/passwd"] {
        let b = p(bad);
        assert_eq!(c.s.stat(&b), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.list(&b), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.read(&b, "", 0, 9), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.begin(&m, &b, true), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.make_folder(&b), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.delete(&m, &b, false), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.set_time(&m, &b, 0), Err(Fault::NotFound), "{bad}");
        assert_eq!(c.s.move_to(&m, &b, &p("got"), false, None).unwrap_err(), Fault::NotFound, "{bad}");
        assert_eq!(c.s.move_to(&m, &p("real/a.txt"), &b, true, None).unwrap_err(), Fault::NotFound, "{bad}");
        let id = c.s.begin(&m, &p("tmp"), false).unwrap();
        assert_eq!(c.s.commit(&m, &id, &b, None, None).unwrap_err(), Fault::NotFound, "{bad}");
        c.s.abort(&m, &id).unwrap();
    }
    // Deleting a folder with a link in it doesn't follow the link.
    c.s.delete(&m, &p("real"), false).unwrap();
    c.s.empty_trash().unwrap();
    assert_eq!(fs::read_to_string(c.drive.join("secret.txt")).unwrap(), "outside");
    assert!(std::path::Path::new("/etc/passwd").exists());
}
