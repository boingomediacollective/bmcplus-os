//! A second drive on the PC that gets a copy of everything by itself. `Files` there is the folder as
//! it is now; whatever a copy would replace or remove waits in `Older` for 30 days first.
use crate::{hex, now_ms, random, store::Store};
use cap_std::{
    ambient_authority,
    fs::{Dir, Metadata, OpenOptions},
};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    ffi::OsString,
    io::{self, ErrorKind, Read, Write},
    path::{Path, PathBuf},
    sync::atomic::{AtomicBool, Ordering::SeqCst},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

pub const FOLDER: &str = "BMC+ Backup";
const FILES: &str = "Files";
const OLDER: &str = "Older";
const MARK: &str = "backup.json";
const COMING: &str = "coming";
const FILL: &str = "System/fill.json";
const DAY: i64 = 24 * 60 * 60 * 1000;
const DAYS: i64 = 30;
const RESERVE: u64 = 1 << 30;
const DEEPEST: usize = 200;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Mark {
    pub id: String,
    /// The shared drive this is a copy of.
    pub of: String,
    /// When the last full round ended.
    pub done: i64,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Round {
    pub copied: u64,
    /// Open in a program, or changed while being copied. The next round takes them.
    pub missed: u64,
    /// Didn't fit.
    pub full: bool,
}

fn write_mark(place: &Path, m: &Mark) -> io::Result<()> {
    std::fs::write(place.join("backup.new"), serde_json::to_vec(m)?)?;
    std::fs::rename(place.join("backup.new"), place.join(MARK))
}

pub fn read(place: &Path) -> Option<Mark> {
    serde_json::from_slice(&std::fs::read(place.join(MARK)).ok()?).ok()
}

/// Make the folder on a second drive. One that already backs up another shared drive isn't touched.
pub fn create(drive: &Path, of: &str) -> io::Result<PathBuf> {
    let place = if drive.file_name().is_some_and(|n| n == FOLDER) { drive.to_owned() } else { drive.join(FOLDER) };
    if let Some(m) = read(&place) {
        return if m.of == of { Ok(place) } else { Err(ErrorKind::AlreadyExists.into()) };
    }
    std::fs::create_dir_all(place.join(FILES))?;
    std::fs::create_dir_all(place.join(OLDER))?;
    write_mark(&place, &Mark { id: hex(&random::<16>()), of: of.into(), done: 0 })?;
    Ok(place)
}

fn real(p: PathBuf) -> io::Result<Dir> {
    if !std::fs::symlink_metadata(&p)?.is_dir() {
        return Err(ErrorKind::NotADirectory.into());
    }
    Dir::open_ambient_dir(p, ambient_authority())
}

struct Work<'a> {
    top: Dir,
    place: &'a Path,
    /// Where replaced things go. None when filling a new drive, where nothing is ever replaced.
    older: Option<String>,
    stop: &'a AtomicBool,
    round: Round,
    reserve: u64,
}

/// One round: makes the copy match the shared folder.
pub fn copy(shared: &Path, id: &str, place: &Path, stop: &AtomicBool) -> io::Result<Round> {
    copy_with(shared, id, place, stop, RESERVE)
}

pub fn copy_with(shared: &Path, id: &str, place: &Path, stop: &AtomicBool, reserve: u64) -> io::Result<Round> {
    let mut mark = read(place).filter(|m| m.of == id).ok_or(ErrorKind::NotFound)?;
    // An empty folder where the drive used to be must never look like "everything was deleted".
    if Store::identify(shared).as_deref() != Some(id) {
        return Err(ErrorKind::NotFound.into());
    }
    let (from, to) = (real(shared.join(FILES))?, real(place.join(FILES))?);
    let mut w = Work { top: real(place.to_owned())?, place, older: Some(day(now_ms())), stop, round: Round::default(), reserve };
    real(place.join(OLDER))?;
    w.prune(DAYS)?;
    w.folder(&from, &to, Path::new(""), 0)?;
    // Still the same drive at the end, or what it said about its files can't be trusted.
    if Store::identify(shared).as_deref() != Some(id) {
        return Err(ErrorKind::NotFound.into());
    }
    if !w.round.full && w.round.missed == 0 {
        mark.done = now_ms();
        write_mark(place, &mark)?;
    }
    Ok(w.round)
}

/// A new drive takes the place of a lost one: it gets the old one's name tag, so the laptops know it,
/// and is filled from the backup before anyone sees it.
pub fn fill_later(drive: &Path, backup: &Path) -> io::Result<PathBuf> {
    let m = read(backup).ok_or(ErrorKind::NotFound)?;
    let place = Store::create_as(drive, &m.of)?;
    std::fs::write(place.join(FILL), serde_json::to_vec(backup)?)?;
    Ok(place)
}

/// True while a new drive still waits to be filled.
pub fn waiting(place: &Path) -> bool {
    place.join(FILL).exists()
}

pub fn fill(place: &Path, id: &str, backup: &Path, stop: &AtomicBool) -> io::Result<Round> {
    read(backup).filter(|m| m.of == id).ok_or(ErrorKind::NotFound)?;
    let (from, to) = (real(backup.join(FILES))?, real(place.join(FILES))?);
    let mut w = Work { top: real(place.join("System"))?, place, older: None, stop, round: Round::default(), reserve: RESERVE };
    w.folder(&from, &to, Path::new(""), 0)?;
    if !w.round.full && w.round.missed == 0 {
        std::fs::remove_file(place.join(FILL))?;
    }
    Ok(w.round)
}

type Names = HashMap<OsString, Metadata>;

impl Work<'_> {
    fn go_on(&self) -> io::Result<()> {
        if self.stop.load(SeqCst) { Err(ErrorKind::Interrupted.into()) } else { Ok(()) }
    }

    fn names(d: &Dir) -> io::Result<Names> {
        let mut out = Names::new();
        for e in d.entries()? {
            let e = e?;
            match d.symlink_metadata(e.file_name()) {
                Ok(m) if m.is_dir() || m.is_file() => {
                    out.insert(e.file_name(), m);
                }
                Ok(_) => {} // links are never followed or copied
                Err(x) if x.kind() == ErrorKind::NotFound => {}
                Err(x) => return Err(x),
            }
        }
        Ok(out)
    }

    fn folder(&mut self, from: &Dir, to: &Dir, at: &Path, deep: usize) -> io::Result<()> {
        if deep > DEEPEST {
            self.round.missed += 1;
            return Ok(());
        }
        let (new, old) = (Self::names(from)?, Self::names(to)?);
        for (n, m) in &old {
            if self.older.is_some() && new.get(n).is_none_or(|x| x.is_dir() != m.is_dir()) {
                self.go_on()?;
                self.retire(to, at, n)?;
            }
        }
        for (n, m) in &new {
            self.go_on()?;
            let there = old.get(n).filter(|o| o.is_dir() == m.is_dir());
            if m.is_dir() {
                if there.is_none() {
                    to.create_dir(n)?;
                }
                let (Ok(a), b) = (from.open_dir(n), to.open_dir(n)?) else {
                    self.round.missed += 1; // renamed a moment ago
                    continue;
                };
                self.folder(&a, &b, &at.join(n), deep + 1)?;
            } else if there.is_none_or(|o| !same(m, o)) {
                self.file(from, to, at, n, there.is_some())?;
            }
        }
        Ok(())
    }

    fn file(&mut self, from: &Dir, to: &Dir, at: &Path, n: &OsString, replaces: bool) -> io::Result<()> {
        let opened = from.open(n).and_then(|f| f.metadata().map(|m| (f, m)));
        let Ok((mut f, m)) = opened else {
            self.round.missed += 1;
            return Ok(());
        };
        if !self.make_room(m.len())? {
            self.round.full = true;
            return Ok(());
        }
        let mut out = self.top.open_with(COMING, OpenOptions::new().write(true).create(true).truncate(true))?;
        let mut b = vec![0; 1 << 20];
        let mut all = 0;
        loop {
            self.go_on()?;
            let k = match f.read(&mut b) {
                Ok(k) => k,
                Err(e) => {
                    log::warn!("backup: reading: {e}");
                    self.round.missed += 1;
                    return Ok(());
                }
            };
            if k == 0 {
                break;
            }
            all += k as u64;
            out.write_all(&b[..k])?;
        }
        let now = f.metadata()?;
        if all != m.len() || !same(&m, &now) {
            self.round.missed += 1; // someone is writing to it
            return Ok(());
        }
        let out = out.into_std();
        out.set_times(std::fs::FileTimes::new().set_modified(time(&m)))?;
        out.sync_all()?;
        drop(out);
        if replaces && self.older.is_some() {
            self.retire(to, at, n)?;
        }
        self.top.rename(COMING, to, n)?;
        self.round.copied += 1;
        Ok(())
    }

    /// Out of the copy, into today's folder of older things.
    fn retire(&mut self, d: &Dir, at: &Path, n: &OsString) -> io::Result<()> {
        let Some(day) = &self.older else { return Ok(()) };
        let home = Path::new(OLDER).join(day).join(at);
        self.top.create_dir_all(&home)?;
        let mut to = home.join(n);
        let mut i = 1;
        while self.top.symlink_metadata(&to).is_ok() {
            i += 1;
            let p = Path::new(n);
            let mut name = p.file_stem().unwrap_or(n).to_owned();
            name.push(format!(" ({i})"));
            if let Some(x) = p.extension() {
                name.push(".");
                name.push(x);
            }
            to = home.join(name);
        }
        d.rename(n, &self.top, to)
    }

    fn days(&self) -> io::Result<Vec<String>> {
        let mut v: Vec<String> = self.top.read_dir(OLDER)?.flatten().filter_map(|e| e.file_name().into_string().ok()).filter(|n| n.len() == 10).collect();
        v.sort();
        Ok(v)
    }

    fn prune(&self, days: i64) -> io::Result<()> {
        let last = day(now_ms() - days * DAY);
        for d in self.days()?.iter().filter(|d| **d < last) {
            self.top.remove_dir_all(Path::new(OLDER).join(d))?;
        }
        Ok(())
    }

    /// Today's copy matters more than old ones, so the oldest go first when it gets tight.
    fn make_room(&self, len: u64) -> io::Result<bool> {
        loop {
            if fs4::available_space(self.place)? >= len.saturating_add(self.reserve) {
                return Ok(true);
            }
            let Some(d) = self.older.as_ref().and(self.days()?.into_iter().next()) else { return Ok(false) };
            self.top.remove_dir_all(Path::new(OLDER).join(d))?;
        }
    }
}

fn time(m: &Metadata) -> SystemTime {
    m.modified().map(|t| t.into_std()).unwrap_or(UNIX_EPOCH)
}

/// Drives made for cameras and sticks only know every other second.
fn same(a: &Metadata, b: &Metadata) -> bool {
    let (x, y) = (time(a), time(b));
    a.len() == b.len() && x.duration_since(y).or_else(|_| y.duration_since(x)).is_ok_and(|d| d <= Duration::from_secs(2))
}

/// 2026-12-29, in UTC.
fn day(ms: i64) -> String {
    let z = ms.div_euclid(DAY) + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + i64::from(m <= 2);
    format!("{y:04}-{m:02}-{:02}", doy - (153 * mp + 2) / 5 + 1)
}

#[test]
fn days() {
    assert_eq!(day(0), "1970-01-01");
    assert_eq!(day(1_798_502_400_000), "2026-12-29");
    assert_eq!(day(1_709_164_800_000), "2024-02-29");
}
