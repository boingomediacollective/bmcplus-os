//! The folder itself. `Files` is what people see; `System` beside it holds uploads in progress and
//! the trash, and can't be named by any path that arrives over the link.
use crate::{
    hex, ms,
    names::{self, Rel},
    now_ms,
    proto::{Binned, Entry, Event, Fault, PIECE},
    random,
};
use cap_std::{
    ambient_authority,
    fs::{Dir, File, Metadata, OpenOptions},
};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    io::{self, ErrorKind, Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
    sync::{Arc, Mutex, MutexGuard},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

pub const FOLDER: &str = "BMC+ Shared";
const FILES: &str = "Files";
const SYSTEM: &str = "System";
const STAGE: &str = "Uploads";
const TRASH: &str = "Trash";
const MARK: &str = "drive.json";
const NOTES: &str = "notes.json";
pub const TRASH_DAYS: i64 = 30;
/// Always left on the drive.
const RESERVE: u64 = 1 << 30;
const MOST_ENTRIES: usize = 100_000;
const MOST_STAGES: usize = 64;
const STAGE_IDLE: Duration = Duration::from_secs(60 * 60);
const MOST_PROJECTS: usize = 200;
const MOST_NOTES: usize = 20_000;

type Res<T> = Result<T, Fault>;

/// Who is asking: one linked laptop, and the person it belongs to.
#[derive(Clone, Debug, PartialEq)]
pub struct Who {
    pub laptop: String,
    pub person: String,
}

#[derive(Clone, Serialize, Deserialize)]
struct Note {
    person: String,
    stamp: String,
    turn: u64,
}
#[derive(Default, Serialize, Deserialize)]
struct Notes {
    turn: u64,
    files: HashMap<String, Note>,
    /// Active projects: both laptops keep a copy of these as a backup.
    #[serde(default)]
    projects: Vec<String>,
}
#[derive(Serialize, Deserialize)]
struct Mark {
    id: String,
}

struct Stage {
    owner: String,
    file: Arc<Mutex<File>>,
    used: Instant,
    len: u64,
}

pub struct Store {
    place: PathBuf,
    id: String,
    files: Dir,
    system: Dir,
    reserve: u64,
    /// Held while anything is put in place, moved or removed.
    turn: Mutex<Notes>,
    dirty: std::sync::atomic::AtomicBool,
    stages: Mutex<HashMap<String, Stage>>,
    tell: Box<dyn Fn(Event) + Send + Sync>,
}

fn fault(e: io::Error) -> Fault {
    match e.kind() {
        ErrorKind::NotFound => Fault::NotFound,
        ErrorKind::AlreadyExists => Fault::Exists,
        ErrorKind::DirectoryNotEmpty => Fault::NotEmpty,
        ErrorKind::IsADirectory => Fault::IsFolder,
        ErrorKind::NotADirectory => Fault::NotFolder,
        ErrorKind::StorageFull | ErrorKind::QuotaExceeded => Fault::Full,
        ErrorKind::ResourceBusy | ErrorKind::ExecutableFileBusy => Fault::Busy,
        _ => match e.raw_os_error() {
            #[cfg(windows)]
            Some(32 | 33 | 5) => Fault::Busy, // open in another program, or about to be gone
            #[cfg(windows)]
            Some(21 | 55 | 433 | 1167 | 1006) => Fault::DriveGone,
            #[cfg(windows)]
            Some(145) => Fault::NotEmpty,
            _ => {
                log::warn!("disk: {e}");
                Fault::Failed
            }
        },
    }
}

fn locked<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

fn stamp(m: &Metadata) -> String {
    let t = m.modified().map(|t| t.into_std()).unwrap_or(UNIX_EPOCH);
    let n = t.duration_since(UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or(0);
    format!("{n:x}-{:x}", m.len())
}

fn time_of(changed: i64) -> SystemTime {
    // Between 1980 and 2107, which every Windows drive can hold.
    UNIX_EPOCH + Duration::from_millis(changed.clamp(315_619_200_000, 4_354_732_800_000) as u64)
}

/// Opens a folder on a drive itself; everything else is reached from inside it.
pub(crate) fn root(p: &Path) -> std::io::Result<Dir> {
    let d = Dir::open_ambient_dir(p, ambient_authority())?;
    #[cfg(windows)] // the sandbox may not ask Windows where it is, so remember
    winx::file::given(&d.try_clone()?.into_std_file(), p)?;
    Ok(d)
}

/// All the room on a folder's drive, and what is free.
pub(crate) fn room_at(p: &Path) -> std::io::Result<(u64, u64)> {
    #[cfg(windows)] // fs4 asks about the whole drive, which the sandbox may not
    {
        use std::os::windows::ffi::OsStrExt;
        let name: Vec<u16> = p.as_os_str().encode_wide().chain([0]).collect();
        let (mut free, mut all) = (0, 0);
        // SAFETY: the name ends, and both numbers live past the call.
        let ok = unsafe { windows_sys::Win32::Storage::FileSystem::GetDiskFreeSpaceExW(name.as_ptr(), &mut free, &mut all, std::ptr::null_mut()) };
        if ok == 0 { Err(std::io::Error::last_os_error()) } else { Ok((all, free)) }
    }
    #[cfg(not(windows))]
    fs4::statvfs(p).map(|s| (s.total_space(), s.available_space()))
}

impl Store {
    /// Make the folder on a drive someone picked. Keeps what is already in it.
    pub fn create(drive: &Path) -> io::Result<PathBuf> {
        Self::create_as(drive, &hex(&random::<16>()))
    }

    /// The same, for a drive that takes another one's place.
    pub fn create_as(drive: &Path, id: &str) -> io::Result<PathBuf> {
        let place = if drive.file_name().is_some_and(|n| n == FOLDER) { drive.to_owned() } else { drive.join(FOLDER) };
        std::fs::create_dir_all(place.join(FILES))?;
        std::fs::create_dir_all(place.join(SYSTEM).join(STAGE))?;
        std::fs::create_dir_all(place.join(SYSTEM).join(TRASH))?;
        let mark = place.join(SYSTEM).join(MARK);
        if !mark.exists() {
            std::fs::write(mark, serde_json::to_vec(&Mark { id: id.into() })?)?;
        }
        Ok(place)
    }

    /// Which drive this is, so another one that gets the same letter is never used by mistake.
    pub fn identify(place: &Path) -> Option<String> {
        let b = std::fs::read(place.join(SYSTEM).join(MARK)).ok()?;
        serde_json::from_slice::<Mark>(&b).ok().map(|m| m.id)
    }

    pub fn open(place: &Path, id: &str, tell: impl Fn(Event) + Send + Sync + 'static) -> Res<Self> {
        Self::open_with(place, id, RESERVE, tell)
    }

    pub fn open_with(place: &Path, id: &str, reserve: u64, tell: impl Fn(Event) + Send + Sync + 'static) -> Res<Self> {
        if Self::identify(place).as_deref() != Some(id) {
            return Err(Fault::DriveGone);
        }
        let real = |n: &str| {
            let p = place.join(n);
            // The two folders themselves must be real folders, not links to somewhere else.
            if !std::fs::symlink_metadata(&p).map_err(fault)?.is_dir() {
                return Err(Fault::DriveGone);
            }
            root(&p).map_err(fault)
        };
        let (files, system) = (real(FILES)?, real(SYSTEM)?);
        for d in [STAGE, TRASH] {
            match system.create_dir(d) {
                Err(e) if e.kind() != ErrorKind::AlreadyExists => return Err(fault(e)),
                _ => {}
            }
        }
        // Uploads don't survive a restart of this program.
        for old in system.read_dir(STAGE).map_err(fault)?.flatten() {
            let _ = system.remove_file(Path::new(STAGE).join(old.file_name()));
        }
        let notes = system.read(NOTES).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        let s = Store {
            place: place.to_owned(),
            id: id.to_owned(),
            files,
            system,
            reserve,
            turn: Mutex::new(notes),
            dirty: false.into(),
            stages: Mutex::default(),
            tell: Box::new(tell),
        };
        s.tidy();
        Ok(s)
    }

    pub fn projects(&self) -> (String, Vec<String>) {
        (self.id.clone(), locked(&self.turn).projects.clone())
    }
    pub fn set_project(&self, p: &Rel, on: bool) -> Res<()> {
        if p.is_root() {
            return Err(Fault::BadName);
        }
        if on {
            self.stat(p)?;
        }
        {
            let mut n = locked(&self.turn);
            n.projects.retain(|x| Rel::parse(x).is_ok_and(|x| x.key() != p.key()));
            if on {
                if n.projects.len() >= MOST_PROJECTS {
                    return Err(Fault::TooMuch);
                }
                n.projects.push(p.to_string());
            }
        }
        self.dirty.store(true, std::sync::atomic::Ordering::Relaxed);
        self.save();
        (self.tell)(Event::Projects);
        Ok(())
    }

    pub fn files_folder(&self) -> PathBuf {
        self.place.join(FILES)
    }

    pub fn here(&self) -> bool {
        Self::identify(&self.place).as_deref() == Some(&self.id)
    }

    fn gone(&self, f: Fault) -> Fault {
        if matches!(f, Fault::NotFound | Fault::Failed) && !self.here() { Fault::DriveGone } else { f }
    }

    /// Refuses a path with a link or junction anywhere in it. cap-std would keep such a path inside
    /// the folder anyway; this also stops one that points back inside.
    fn no_links(&self, p: &Rel) -> Res<()> {
        for step in p.steps() {
            match self.files.symlink_metadata(step) {
                Ok(m) if m.is_symlink() => return Err(Fault::NotFound),
                Ok(_) => {}
                Err(e) if e.kind() == ErrorKind::NotFound => return Ok(()),
                Err(e) => return Err(fault(e)),
            }
        }
        Ok(())
    }

    fn look(&self, p: &Rel) -> Res<Option<Metadata>> {
        self.no_links(p)?;
        let r = if p.is_root() { self.files.dir_metadata() } else { self.files.symlink_metadata(p.as_str()) };
        match r {
            Ok(m) if m.is_dir() || m.is_file() => Ok(Some(m)),
            Ok(_) => Err(Fault::BadName),
            Err(e) if matches!(e.kind(), ErrorKind::NotFound | ErrorKind::NotADirectory) => {
                if self.here() { Ok(None) } else { Err(Fault::DriveGone) }
            }
            Err(e) => Err(self.gone(fault(e))),
        }
    }

    fn entry(notes: &Notes, p: &Rel, m: &Metadata) -> Entry {
        let folder = m.is_dir();
        let mut version = stamp(m);
        if let Some(n) = notes.files.get(&p.key()).filter(|n| n.stamp == version) {
            version = format!("{version}-{:x}", n.turn);
        }
        Entry {
            name: p.name().to_owned(),
            folder,
            size: if folder { 0 } else { m.len() },
            changed: m.modified().map(|t| ms(t.into_std())).unwrap_or(0),
            version: if folder { String::new() } else { version },
        }
    }

    pub fn stat(&self, p: &Rel) -> Res<Entry> {
        let m = self.look(p)?.ok_or(Fault::NotFound)?;
        Ok(Self::entry(&locked(&self.turn), p, &m))
    }

    pub fn list(&self, p: &Rel) -> Res<Vec<Entry>> {
        if !self.look(p)?.ok_or(Fault::NotFound)?.is_dir() {
            return Err(Fault::NotFolder);
        }
        let all = if p.is_root() { self.files.entries() } else { self.files.read_dir(p.as_str()) };
        let mut found = Vec::new();
        for e in all.map_err(|e| self.gone(fault(e)))? {
            let Ok(e) = e else { continue };
            // Names Linux and Windows can't both hold, links and the like stay out of sight.
            let Some(child) = e.file_name().to_str().and_then(|n| p.join(n).ok()) else { continue };
            let Ok(m) = e.metadata() else { continue };
            if m.is_symlink() || !(m.is_dir() || m.is_file()) {
                continue;
            }
            if found.len() >= MOST_ENTRIES {
                return Err(Fault::TooMuch);
            }
            found.push((child, m));
        }
        let notes = locked(&self.turn);
        Ok(found.iter().map(|(c, m)| Self::entry(&notes, c, m)).collect())
    }

    pub fn read(&self, p: &Rel, version: &str, offset: u64, len: u32) -> Res<Vec<u8>> {
        let m = self.look(p)?.ok_or(Fault::NotFound)?;
        if m.is_dir() {
            return Err(Fault::IsFolder);
        }
        let mut f = self.files.open(p.as_str()).map_err(|e| self.gone(fault(e)))?;
        // Checked on the open file, so what is read is what was asked for.
        let now = Self::entry(&locked(&self.turn), p, &f.metadata().map_err(fault)?);
        if now.version != version {
            return Err(Fault::Changed);
        }
        piece(&mut f, offset, len).map_err(|e| self.gone(fault(e)))
    }

    pub fn room(&self) -> Res<(u64, u64)> {
        let (all, free) = room_at(&self.place).map_err(|e| self.gone(fault(e)))?;
        Ok((all, free.saturating_sub(self.reserve)))
    }

    fn stage_name(id: &str) -> PathBuf {
        Path::new(STAGE).join(id)
    }

    pub fn begin(&self, who: &Who, p: &Rel, keep: bool) -> Res<String> {
        if p.is_root() {
            return Err(Fault::IsFolder);
        }
        let now = self.look(p)?;
        if now.as_ref().is_some_and(|m| m.is_dir()) {
            return Err(Fault::IsFolder);
        }
        {
            let mut stages = locked(&self.stages);
            let old: Vec<_> = stages.iter().filter(|(_, s)| s.used.elapsed() > STAGE_IDLE).map(|(i, _)| i.clone()).collect();
            for id in old {
                stages.remove(&id);
                let _ = self.system.remove_file(Self::stage_name(&id));
            }
            if stages.values().filter(|s| s.owner == who.laptop).count() >= MOST_STAGES {
                return Err(Fault::TooMuch);
            }
        }
        let id = hex(&random::<16>());
        let name = Self::stage_name(&id);
        let mut f = self
            .system
            .open_with(&name, OpenOptions::new().read(true).write(true).create_new(true))
            .map_err(|e| self.gone(fault(e)))?;
        let mut len = 0;
        if let (true, Some(m)) = (keep, now) {
            let copied = if m.len() > self.room()?.1 {
                Err(Fault::Full)
            } else {
                self.files.open(p.as_str()).and_then(|mut from| io::copy(&mut from, &mut f)).map_err(fault)
            };
            match copied {
                Ok(n) => len = n,
                Err(e) => {
                    drop(f);
                    let _ = self.system.remove_file(&name);
                    return Err(e);
                }
            }
        }
        let s = Stage { owner: who.laptop.clone(), file: Arc::new(Mutex::new(f)), used: Instant::now(), len };
        locked(&self.stages).insert(id.clone(), s);
        Ok(id)
    }

    /// Someone else's upload looks the same as one that never was.
    fn stage<T>(&self, who: &Who, id: &str, f: impl FnOnce(&mut Stage) -> Res<T>) -> Res<T> {
        let mut all = locked(&self.stages);
        let s = all.get_mut(id).filter(|s| s.owner == who.laptop).ok_or(Fault::NotFound)?;
        s.used = Instant::now();
        f(s)
    }

    fn grow(&self, who: &Who, id: &str, to: u64) -> Res<Arc<Mutex<File>>> {
        let free = self.room()?.1;
        self.stage(who, id, |s| {
            if to > s.len {
                if to - s.len > free {
                    return Err(Fault::Full);
                }
                s.len = to;
            }
            Ok(s.file.clone())
        })
    }

    pub fn write(&self, who: &Who, id: &str, offset: u64, data: &[u8]) -> Res<()> {
        if data.len() > PIECE {
            return Err(Fault::TooMuch);
        }
        let end = offset.checked_add(data.len() as u64).ok_or(Fault::TooMuch)?;
        let f = self.grow(who, id, end)?;
        let mut f = locked(&f);
        f.seek(SeekFrom::Start(offset)).and_then(|_| f.write_all(data)).map_err(|e| self.gone(fault(e)))
    }

    pub fn resize(&self, who: &Who, id: &str, len: u64) -> Res<()> {
        let f = self.grow(who, id, len)?;
        self.stage(who, id, |s| {
            s.len = len;
            Ok(())
        })?;
        locked(&f).set_len(len).map_err(|e| self.gone(fault(e)))
    }

    pub fn read_stage(&self, who: &Who, id: &str, offset: u64, len: u32) -> Res<Vec<u8>> {
        let f = self.stage(who, id, |s| Ok(s.file.clone()))?;
        piece(&mut locked(&f), offset, len).map_err(|e| self.gone(fault(e)))
    }

    pub fn abort(&self, who: &Who, id: &str) -> Res<()> {
        self.stage(who, id, |_| Ok(()))?;
        locked(&self.stages).remove(id);
        let _ = self.system.remove_file(Self::stage_name(id));
        Ok(())
    }

    /// Puts an upload in place. Returns where, and whether that isn't where it was meant to go.
    pub fn commit(&self, who: &Who, id: &str, p: &Rel, base: Option<&str>, changed: Option<i64>) -> Res<(Rel, Entry, bool)> {
        if p.is_root() {
            return Err(Fault::IsFolder);
        }
        let file = self.stage(who, id, |s| Ok(s.file.clone()))?;
        {
            let f = locked(&file);
            if let Some(c) = changed {
                f.set_times_to(time_of(c)).map_err(|e| self.gone(fault(e)))?;
            }
            f.sync_all().map_err(|e| self.gone(fault(e)))?;
        }
        let mut notes = locked(&self.turn);
        let now = self.look(p)?;
        if now.as_ref().is_some_and(|m| m.is_dir()) {
            return Err(Fault::IsFolder);
        }
        self.folders_for(p)?;
        // Closed first: Windows won't move a file that is open for writing here.
        locked(&self.stages).remove(id);
        let Ok(f) = Arc::try_unwrap(file) else {
            let _ = self.system.remove_file(Self::stage_name(id));
            return Err(Fault::Busy); // something was still being written to it
        };
        drop(f);
        let from = Self::stage_name(id);
        let current = now.as_ref().map(|m| Self::entry(&notes, p, m).version);
        let mut clash = match (&current, base) {
            (None, _) => false,
            (Some(c), Some(b)) => c != b,
            (Some(_), None) => true,
        };
        if !clash {
            if current.is_some() && notes.files.get(&p.key()).is_none_or(|n| n.person != who.person) {
                self.keep_replaced(&notes, who, p)?;
            }
            match shift(&self.system, &from, &self.files, p.as_str()) {
                Ok(()) => {}
                // Open in a program on the PC: keep both instead of losing the save.
                Err(Fault::Busy) => clash = true,
                Err(e) => return Err(self.gone(e)),
            }
        }
        let mut at = p.clone();
        if clash {
            at = self.free_name(p, &format!(" ({}’s version", names::plain_person(&who.person)), ")")?;
            shift(&self.system, &from, &self.files, at.as_str()).map_err(|e| self.gone(e))?;
        }
        let m = self.files.symlink_metadata(at.as_str()).map_err(fault)?;
        self.sign(&mut notes, who, &at, &m);
        let entry = Self::entry(&notes, &at, &m);
        drop(notes);
        if clash {
            (self.tell)(Event::Clash { path: p.to_string(), copy: at.to_string(), by: who.person.clone() });
        }
        self.changed(&at);
        Ok((at, entry, clash))
    }

    fn sign(&self, notes: &mut Notes, who: &Who, p: &Rel, m: &Metadata) {
        notes.turn += 1;
        let n = Note { person: who.person.clone(), stamp: stamp(m), turn: notes.turn };
        notes.files.insert(p.key(), n);
        if notes.files.len() > MOST_NOTES {
            let old = notes.turn.saturating_sub(MOST_NOTES as u64 / 2);
            notes.files.retain(|_, n| n.turn > old);
        }
        self.dirty.store(true, std::sync::atomic::Ordering::Relaxed);
    }

    /// Folders above `p` that went away while someone was working in them.
    fn folders_for(&self, p: &Rel) -> Res<()> {
        let up = p.parent();
        for step in up.steps() {
            match self.files.create_dir(step) {
                Err(e) if e.kind() != ErrorKind::AlreadyExists => return Err(self.gone(fault(e))),
                _ => {}
            }
        }
        match self.look(&up)? {
            Some(m) if m.is_dir() => Ok(()),
            _ => Err(Fault::NotFolder),
        }
    }

    /// `note` and `end` go around a number when the first try is taken: "(Sam’s version 2)".
    fn free_name(&self, p: &Rel, note: &str, end: &str) -> Res<Rel> {
        for i in 1..1000 {
            let n = if i == 1 { format!("{note}{end}") } else { format!("{note} {i}{end}") };
            let at = p.parent().join(&names::with_note(p.name(), &n))?;
            if self.look(&at)?.is_none() {
                return Ok(at);
            }
        }
        Err(Fault::Exists)
    }

    pub fn set_time(&self, who: &Who, p: &Rel, changed: i64) -> Res<Entry> {
        let mut notes = locked(&self.turn);
        let m = self.look(p)?.ok_or(Fault::NotFound)?;
        if m.is_dir() {
            return Ok(Self::entry(&notes, p, &m)); // folders keep their own time
        }
        let person = notes.files.get(&p.key()).map_or_else(String::new, |n| n.person.clone());
        let f = self.files.open_with(p.as_str(), OpenOptions::new().write(true)).map_err(|e| self.gone(fault(e)))?;
        f.set_times_to(time_of(changed)).map_err(fault)?;
        drop(f);
        let m = self.files.symlink_metadata(p.as_str()).map_err(fault)?;
        self.sign(&mut notes, &Who { laptop: who.laptop.clone(), person }, p, &m);
        Ok(Self::entry(&notes, p, &m))
    }

    pub fn make_folder(&self, p: &Rel) -> Res<Entry> {
        let _turn = locked(&self.turn);
        if self.look(p)?.is_some() {
            return Err(Fault::Exists);
        }
        self.files.create_dir(p.as_str()).map_err(|e| self.gone(fault(e)))?;
        drop(_turn);
        self.changed(p);
        self.stat(p)
    }

    pub fn move_to(&self, who: &Who, from: &Rel, to: &Rel, replace: bool, base: Option<&str>) -> Res<(Rel, Entry, bool)> {
        if from.is_root() || to.is_root() {
            return Err(Fault::BadName);
        }
        if from != to && to.starts_with(from) {
            return Err(Fault::BadName);
        }
        let mut notes = locked(&self.turn);
        let source = self.look(from)?.ok_or(Fault::NotFound)?;
        if !self.look(&to.parent())?.ok_or(Fault::NotFound)?.is_dir() {
            return Err(Fault::NotFolder);
        }
        let mut at = to.clone();
        let mut clash = false;
        // On Windows "a" and "A" are one file, so changing only that isn't replacing anything.
        let same = cfg!(windows) && from.key() == to.key();
        if let Some(there) = self.look(to)?.filter(|_| !same && from != to) {
            if !replace {
                return Err(Fault::Exists);
            }
            match (source.is_dir(), there.is_dir()) {
                (false, true) => return Err(Fault::IsFolder),
                (true, false) => return Err(Fault::NotFolder),
                (true, true) => self.files.remove_dir(to.as_str()).map_err(fault)?, // only ever an empty one
                (false, false) => {
                    let current = Self::entry(&notes, to, &there).version;
                    if base.is_some_and(|b| b != current) {
                        clash = true;
                        at = self.free_name(to, &format!(" ({}’s version", names::plain_person(&who.person)), ")")?;
                    } else if base.is_none() || notes.files.get(&to.key()).is_none_or(|n| n.person != who.person) {
                        self.keep_replaced(&notes, who, to)?;
                    }
                }
            }
        }
        shift(&self.files, from.as_str(), &self.files, at.as_str()).map_err(|e| self.gone(e))?;
        let moved = Self::carry(&mut notes, from, &at);
        let m = self.files.symlink_metadata(at.as_str()).map_err(fault)?;
        if m.is_file() {
            self.sign(&mut notes, who, &at, &m);
        }
        self.dirty.store(true, std::sync::atomic::Ordering::Relaxed);
        let entry = Self::entry(&notes, &at, &m);
        drop(notes);
        if clash {
            (self.tell)(Event::Clash { path: to.to_string(), copy: at.to_string(), by: who.person.clone() });
        }
        self.changed(from);
        self.changed(&at);
        if moved {
            (self.tell)(Event::Projects);
        }
        Ok((at, entry, clash))
    }

    fn carry(notes: &mut Notes, from: &Rel, to: &Rel) -> bool {
        let (a, b) = (from.key(), to.key());
        let moved: Vec<String> = notes.files.keys().filter(|k| **k == a || k.strip_prefix(&a).is_some_and(|r| r.starts_with('/'))).cloned().collect();
        let mut any = false;
        for x in &mut notes.projects {
            if Rel::parse(x).is_ok_and(|x| x.starts_with(from)) {
                any = true;
                *x = format!("{to}{}", &x[from.as_str().len()..]);
            }
        }
        for k in moved {
            if let Some(n) = notes.files.remove(&k) {
                notes.files.insert(format!("{b}{}", &k[a.len()..]), n);
            }
        }
        any
    }

    fn bin(&self, who: &Who, p: &Rel, m: &Metadata, replaced: bool) -> Res<()> {
        let id = format!("{:013}-{}", now_ms().max(0), hex(&random::<8>()));
        let home = Path::new(TRASH).join(&id);
        let b = Binned {
            id,
            name: p.name().into(),
            path: p.to_string(),
            folder: m.is_dir(),
            size: if m.is_dir() { self.weigh(p, 0) } else { m.len() },
            by: who.person.clone(),
            when: now_ms(),
            replaced,
        };
        self.system.create_dir(&home).map_err(|e| self.gone(fault(e)))?;
        // The label first: a thing without a label could never be put back.
        let done = serde_json::to_vec(&b)
            .map_err(io::Error::other)
            .and_then(|l| self.system.write(home.join("label.json"), l))
            .map_err(fault)
            .and_then(|_| shift(&self.files, p.as_str(), &self.system, home.join("item")));
        if let Err(e) = done {
            let _ = self.system.remove_dir_all(&home);
            return Err(self.gone(e));
        }
        Ok(())
    }

    /// Before someone's version is replaced by another person's, theirs goes to the trash.
    fn keep_replaced(&self, _turn: &Notes, who: &Who, p: &Rel) -> Res<()> {
        if let Some(m) = self.look(p)?.filter(|m| m.is_file() && m.len() > 0 && !names::throwaway(p.name())) {
            match self.bin(who, p, &m, true) {
                Ok(()) => (self.tell)(Event::TrashChanged),
                Err(Fault::Busy) => {} // open on the PC; the save itself will then keep both
                Err(e) => return Err(e),
            }
        }
        Ok(())
    }

    fn weigh(&self, p: &Rel, deep: usize) -> u64 {
        if deep > names::DEEPEST {
            return 0;
        }
        let Ok(all) = self.files.read_dir(p.as_str()) else { return 0 };
        all.flatten()
            .filter_map(|e| Some((e.file_name().to_str()?.to_owned(), e.metadata().ok()?)))
            .map(|(n, m)| if m.is_dir() { p.join(&n).map_or(0, |c| self.weigh(&c, deep + 1)) } else { m.len() })
            .sum()
    }

    pub fn delete(&self, who: &Who, p: &Rel, empty_only: bool) -> Res<()> {
        if p.is_root() {
            return Err(Fault::BadName);
        }
        let mut notes = locked(&self.turn);
        let m = self.look(p)?.ok_or(Fault::NotFound)?;
        if empty_only && !m.is_dir() {
            return Err(Fault::NotFolder);
        }
        let gone = if m.is_dir() { self.files.remove_dir(p.as_str()) } else if m.len() == 0 || names::throwaway(p.name()) { self.files.remove_file(p.as_str()) } else { Err(ErrorKind::DirectoryNotEmpty.into()) };
        match gone.map_err(fault) {
            Ok(()) => {}
            Err(Fault::NotEmpty) if !empty_only => self.bin(who, p, &m, false)?,
            Err(e) => return Err(self.gone(e)),
        }
        let key = p.key();
        // The trash has it now, so the laptops can let go of their copies.
        let some = notes.projects.len();
        notes.projects.retain(|x| Rel::parse(x).is_ok_and(|x| !x.starts_with(p)));
        let fewer = notes.projects.len() < some;
        notes.files.retain(|k, _| *k != key && !k.strip_prefix(&key).is_some_and(|r| r.starts_with('/')));
        self.dirty.store(true, std::sync::atomic::Ordering::Relaxed);
        drop(notes);
        self.changed(p);
        (self.tell)(Event::TrashChanged);
        if fewer {
            (self.tell)(Event::Projects);
        }
        Ok(())
    }

    fn label(&self, id: &str) -> Option<Binned> {
        let ok = id.len() < 64 && id.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-');
        let l = ok.then(|| self.system.read(Path::new(TRASH).join(id).join("label.json")).ok())??;
        serde_json::from_slice::<Binned>(&l).ok().filter(|b| b.id == id)
    }

    pub fn trash(&self) -> Res<Vec<Binned>> {
        let all = self.system.read_dir(TRASH).map_err(|e| self.gone(fault(e)))?;
        let mut out: Vec<_> = all.flatten().filter_map(|e| self.label(e.file_name().to_str()?)).collect();
        out.sort_by(|a, b| b.when.cmp(&a.when));
        out.truncate(5000);
        Ok(out)
    }

    pub fn put_back(&self, id: &str) -> Res<Rel> {
        let turn = locked(&self.turn);
        let b = self.label(id).ok_or(Fault::NotFound)?;
        let p = Rel::parse(&b.path)?;
        self.folders_for(&p)?;
        let at = if self.look(&p)?.is_none() { p } else { self.free_name(&p, " (put back", ")")? };
        let home = Path::new(TRASH).join(id);
        shift(&self.system, home.join("item"), &self.files, at.as_str()).map_err(|e| self.gone(e))?;
        let _ = self.system.remove_dir_all(&home);
        drop(turn);
        self.changed(&at);
        (self.tell)(Event::TrashChanged);
        Ok(at)
    }

    /// Only the PC itself offers this.
    pub fn empty_trash(&self) -> Res<()> {
        self.throw_out(i64::MAX);
        (self.tell)(Event::TrashChanged);
        Ok(())
    }

    fn throw_out(&self, before: i64) {
        let _turn = locked(&self.turn);
        let Ok(all) = self.system.read_dir(TRASH) else { return };
        for e in all.flatten() {
            let name = e.file_name();
            let old = match name.to_str().and_then(|n| self.label(n)) {
                Some(b) => b.when < before,
                None => before == i64::MAX,
            };
            if old && let Err(e) = self.system.remove_dir_all(Path::new(TRASH).join(&name)) {
                log::warn!("trash: {e}");
            }
        }
    }

    /// Now and then: throw out old trash and write down who changed what.
    pub fn tidy(&self) {
        self.throw_out(now_ms() - TRASH_DAYS * 24 * 60 * 60 * 1000);
        self.save();
    }

    pub fn save(&self) {
        if !self.dirty.swap(false, std::sync::atomic::Ordering::Relaxed) {
            return;
        }
        let notes = locked(&self.turn);
        let r = serde_json::to_vec(&*notes).map_err(io::Error::other).and_then(|b| {
            self.system.write("notes.new", b)?;
            self.system.rename("notes.new", &self.system, NOTES)
        });
        if let Err(e) = r {
            log::warn!("notes: {e}");
        }
    }

    fn changed(&self, p: &Rel) {
        (self.tell)(Event::Changed { folder: p.parent().to_string() });
    }
}

impl Drop for Store {
    fn drop(&mut self) {
        self.save();
    }
}

/// Virus scanners hold a new file open for a moment, which Windows reports as busy. Waits that out.
fn shift(a: &Dir, from: impl AsRef<Path>, b: &Dir, to: impl AsRef<Path>) -> Res<()> {
    let mut wait = 20;
    loop {
        match a.rename(&from, b, &to).map_err(fault) {
            Err(Fault::Busy) if wait < 700 => std::thread::sleep(Duration::from_millis(wait)),
            r => return r,
        }
        wait *= 2;
    }
}

trait SetTimes {
    fn set_times_to(&self, t: SystemTime) -> io::Result<()>;
}
impl SetTimes for File {
    fn set_times_to(&self, t: SystemTime) -> io::Result<()> {
        self.try_clone()?.into_std().set_times(std::fs::FileTimes::new().set_modified(t))
    }
}

fn piece(f: &mut File, offset: u64, len: u32) -> io::Result<Vec<u8>> {
    let len = (len as usize).min(PIECE);
    f.seek(SeekFrom::Start(offset))?;
    let mut out = Vec::with_capacity(len);
    f.take(len as u64).read_to_end(&mut out)?;
    Ok(out)
}
