//! Copies of chosen files and folders, for when the drive is off. "Keep on this laptop" is one
//! person's choice; a project backed up on both laptops is marked on the drive itself.
use crate::remote::{Remote, Tell, away, locked};
use bmc_drive_core::{
    names::Rel,
    proto::{Answer, Ask, Entry, Fault},
};
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeMap, BTreeSet, HashMap},
    fs, io,
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::{Path, PathBuf},
    sync::{Arc, Mutex, atomic::{AtomicU64, Ordering::Relaxed}},
    time::Duration,
};
use tokio::sync::Notify;

const PIECE: u32 = 1 << 20;
/// The laptops are small. Bigger files are only copied when someone asks for them.
const BIG: u64 = 500 << 20;

#[derive(Default, Serialize, Deserialize)]
struct Index {
    /// What the person chose.
    chosen: Vec<String>,
    /// What is here, by path.
    have: BTreeMap<String, Entry>,
    /// Backed up on both laptops, as the drive last said.
    #[serde(default)]
    projects: Vec<String>,
    /// Which drive the copies are of. When another one takes its place, they may be all that's left.
    #[serde(default)]
    drive: String,
}
impl Index {
    fn wants(&self, p: &str) -> bool {
        self.chosen.iter().chain(&self.projects).any(|c| c == p)
    }
}

#[derive(Clone, Debug, Serialize, PartialEq)]
pub struct Progress {
    pub path: String,
    pub total: u64,
    pub done: u64,
    /// "", "copying", "room" (not enough on this laptop) or "waiting" (the drive is off).
    pub state: &'static str,
    /// Chosen on this laptop.
    pub mine: bool,
    /// Backed up on both.
    pub both: bool,
    /// Files too big for an automatic copy.
    pub big: u64,
}

pub struct Kept {
    dir: PathBuf,
    index: Mutex<Index>,
    progress: Mutex<HashMap<String, Progress>>,
    wake: Notify,
    /// Always left free on the laptop.
    reserve: u64,
    /// Off on the test USB, which has only memory to keep things in.
    backs_up: bool,
    /// Bytes kept of a drive that isn't there any more, until the person says what to do with them.
    lost: AtomicU64,
}

impl Kept {
    pub fn open(dir: PathBuf, reserve: u64, backs_up: bool) -> io::Result<Self> {
        fs::DirBuilder::new().recursive(true).mode(0o700).create(dir.join("files"))?;
        let index = fs::read(dir.join("index.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        Ok(Kept { dir, index: Mutex::new(index), progress: Mutex::default(), wake: Notify::new(), reserve, backs_up, lost: 0.into() })
    }

    // Copies are named by a number, not by their path: nothing from the PC picks a place here.
    fn place(&self, path: &str) -> PathBuf {
        use std::hash::{Hash, Hasher};
        #[allow(deprecated)]
        let mut h = std::hash::SipHasher::new_with_keys(1, 2);
        path.hash(&mut h);
        self.dir.join("files").join(format!("{:016x}-{:x}", h.finish(), path.len()))
    }

    fn save(&self, i: &Index) {
        let r = serde_json::to_vec(i).map_err(io::Error::other).and_then(|b| {
            let new = self.dir.join("index.new");
            fs::write(&new, b)?;
            fs::rename(new, self.dir.join("index.json"))
        });
        if let Err(e) = r {
            log::warn!("kept: {e}");
        }
    }

    pub fn choose(&self, p: &Rel, on: bool) {
        let mut i = locked(&self.index);
        i.chosen.retain(|c| c != p.as_str());
        if on {
            i.chosen.push(p.to_string());
        } else if !i.wants(p.as_str()) {
            locked(&self.progress).remove(p.as_str());
        }
        self.save(&i);
        drop(i);
        self.wake.notify_one();
    }
    pub fn moved(&self, from: &Rel, to: &Rel) {
        let mut i = locked(&self.index);
        let mut any = false;
        let Index { chosen, projects, .. } = &mut *i;
        for c in chosen.iter_mut().chain(projects) {
            if Rel::parse(c).is_ok_and(|c| c.starts_with(from)) {
                *c = format!("{to}{}", &c[from.as_str().len()..]);
                any = true;
            }
        }
        if any {
            self.save(&i);
            drop(i);
            self.wake.notify_one();
        }
    }
    /// No longer linked, so nothing of the drive stays.
    pub fn clear(&self) {
        let mut i = locked(&self.index);
        for k in i.have.keys() {
            let _ = fs::remove_file(self.place(k));
        }
        *i = Index::default();
        self.lost.store(0, Relaxed);
        locked(&self.progress).clear();
        self.save(&i);
    }

    pub fn progress(&self) -> Vec<Progress> {
        let i = locked(&self.index);
        let p = locked(&self.progress);
        let all: BTreeSet<&String> = i.chosen.iter().chain(&i.projects).collect();
        all.into_iter()
            .map(|c| {
                let now = p.get(c).cloned().unwrap_or(Progress { path: c.clone(), total: 0, done: 0, state: "waiting", mine: false, both: false, big: 0 });
                Progress { mine: i.chosen.contains(c), both: i.projects.contains(c), ..now }
            })
            .collect()
    }

    pub fn lost(&self) -> u64 {
        self.lost.load(Relaxed)
    }
    /// Forget the lost drive's copies and start over with this one.
    pub fn let_go(&self) {
        self.clear();
        self.wake.notify_one();
    }

    /// Puts what is kept here on the new drive.
    pub async fn put_back(&self, remote: &Arc<Remote>) -> Result<(), Fault> {
        let Answer::Projects { drive, .. } = remote.ask(Ask::Projects).await? else { return Err(Fault::Failed) };
        let (have, projects) = {
            let i = locked(&self.index);
            (i.have.clone(), i.projects.clone())
        };
        for (path, e) in &have {
            let p = Rel::parse(path)?;
            for up in p.parent().steps().chain(e.folder.then_some(path.as_str())) {
                match remote.ask(Ask::MakeFolder { path: up.into() }).await {
                    Ok(_) | Err(Fault::Exists) => {}
                    Err(f) => return Err(f),
                }
            }
            if e.folder {
                continue;
            }
            // Already there, perhaps from the other laptop.
            if let Ok(Answer::Entry(x)) = remote.ask(Ask::Stat { path: path.clone() }).await
                && x.size == e.size
                && (x.changed - e.changed).abs() <= 2000
            {
                continue;
            }
            let Ok(mut f) = fs::File::open(self.place(path)) else { continue };
            let Answer::Stage(stage) = remote.save(Ask::Begin { path: path.clone(), keep: false }).await? else { return Err(Fault::Failed) };
            let mut at = 0;
            let mut b = vec![0; PIECE as usize];
            loop {
                let n = io::Read::read(&mut f, &mut b).map_err(|_| Fault::Failed)?;
                if n == 0 {
                    break;
                }
                remote.ask_with(Ask::Write { stage: stage.clone(), offset: at }, &b[..n]).await?;
                at += n as u64;
            }
            remote.save(Ask::Commit { stage, path: path.clone(), base: None, changed: Some(e.changed) }).await?;
        }
        for p in projects {
            remote.ask(Ask::SetProject { path: p, on: true }).await?;
        }
        let mut i = locked(&self.index);
        i.drive = drive;
        self.lost.store(0, Relaxed);
        self.save(&i);
        drop(i);
        self.wake.notify_one();
        Ok(())
    }

    /// Everything kept in a folder, or nothing if that folder isn't here.
    pub fn list(&self, p: &Rel) -> Option<HashMap<String, Entry>> {
        let i = locked(&self.index);
        let mut out = HashMap::new();
        let mut here = false;
        for (path, e) in &i.have {
            let Some(rest) = (if p.is_root() { Some(path.as_str()) } else { path.strip_prefix(p.as_str()).and_then(|r| if r.is_empty() { Some(r) } else { r.strip_prefix('/') }) }) else { continue };
            here = here || !rest.is_empty() || e.folder;
            match rest.split_once('/') {
                None if rest.is_empty() => {}
                None => {
                    out.insert(rest.to_owned(), e.clone());
                }
                Some((folder, _)) => {
                    out.entry(folder.to_owned()).or_insert_with(|| Entry { name: folder.into(), folder: true, size: 0, changed: e.changed, version: String::new() });
                }
            }
        }
        here.then_some(out)
    }

    /// The copy here, if it is this version.
    pub fn file(&self, p: &Rel, version: &str) -> Option<fs::File> {
        let i = locked(&self.index);
        let e = i.have.get(p.as_str()).filter(|e| !e.folder && e.version == version)?;
        let f = fs::File::open(self.place(p.as_str())).ok()?;
        (f.metadata().ok()?.len() == e.size).then_some(f)
    }

    /// Keeps the copies fresh, for as long as this program runs.
    pub async fn work(remote: Arc<Remote>) {
        let mut hear = remote.tell.subscribe();
        loop {
            let me = &remote.kept;
            if remote.on() {
                me.round(&remote).await;
            }
            let _ = remote.tell.send(Tell::Kept);
            loop {
                tokio::select! {
                    _ = me.wake.notified() => break,
                    _ = tokio::time::sleep(Duration::from_secs(600)) => break,
                    t = hear.recv() => match t {
                        Ok(Tell::Projects) => break,
                        Ok(Tell::Changed(_)) if { let i = locked(&me.index); !i.chosen.is_empty() || !i.projects.is_empty() } => {
                            // Let a burst of changes finish first.
                            tokio::time::sleep(Duration::from_secs(2)).await;
                            hear = hear.resubscribe();
                            break;
                        }
                        Err(tokio::sync::broadcast::error::RecvError::Closed) => return,
                        _ => {}
                    }
                }
            }
        }
    }

    async fn round(&self, remote: &Arc<Remote>) {
        let Ok(Answer::Projects { drive, paths }) = remote.ask(Ask::Projects).await else { return };
        let chosen = {
            let mut i = locked(&self.index);
            if i.drive != drive {
                if !i.have.is_empty() && !i.drive.is_empty() {
                    self.lost.store(i.have.values().map(|e| e.size).sum::<u64>().max(1), Relaxed);
                    return;
                }
                i.drive = drive;
                self.save(&i);
            }
            self.lost.store(0, Relaxed);
            let paths: Vec<String> = if self.backs_up { paths.into_iter().filter(|p| Rel::parse(p).is_ok()).collect() } else { vec![] };
            if i.projects != paths {
                let old = std::mem::replace(&mut i.projects, paths);
                let mut now = locked(&self.progress);
                old.iter().filter(|p| !i.wants(p)).for_each(|p| {
                    now.remove(p);
                });
                self.save(&i);
            }
            i.chosen.iter().chain(&i.projects).cloned().collect::<BTreeSet<_>>()
        };
        let mut want: BTreeMap<String, Entry> = BTreeMap::new();
        for c in &chosen {
            let Ok(p) = Rel::parse(c) else { continue };
            let mut mine = Vec::new();
            match walk(remote, &p, &mut mine).await {
                Ok(()) => {}
                // It was deleted or moved on the drive: keep the copy until the person lets it go.
                Err(Fault::NotFound) => {
                    let i = locked(&self.index);
                    mine.extend(i.have.iter().filter(|(k, _)| Rel::parse(k).is_ok_and(|k| k.starts_with(&p))).map(|(k, e)| (k.clone(), e.clone())));
                    want.extend(mine);
                    continue;
                }
                Err(_) => return,
            }
            let auto = !locked(&self.index).chosen.contains(c);
            let mut big = 0;
            if auto {
                mine.retain(|(_, e)| {
                    big += u64::from(e.size > BIG);
                    e.size <= BIG
                });
            }
            let total = mine.iter().map(|(_, e)| e.size).sum();
            let mut now = Progress { path: c.clone(), total, done: 0, state: "copying", mine: false, both: false, big };
            for (path, e) in mine {
                let have = locked(&self.index).have.get(&path).is_some_and(|h| h.version == e.version && h.folder == e.folder);
                if !have {
                    locked(&self.progress).insert(c.clone(), now.clone());
                    match self.fetch(remote, &path, &e, c, &now).await {
                        Ok(()) => {
                            let mut i = locked(&self.index);
                            if !i.wants(c) {
                                self.wake.notify_one();
                                return;
                            }
                            i.have.insert(path.clone(), e.clone());
                            self.save(&i);
                        }
                        Err(Fault::Full) => {
                            now.state = "room";
                            break;
                        }
                        Err(f) if away(f) => return,
                        Err(_) => {} // changed or went away meanwhile; the next round sorts it out
                    }
                    let _ = remote.tell.send(Tell::Kept);
                }
                now.done += e.size;
                want.insert(path, e);
            }
            if now.state == "copying" {
                now.state = "";
            }
            locked(&self.progress).insert(c.clone(), now);
        }
        // Let go of what isn't wanted any more.
        let mut i = locked(&self.index);
        if i.chosen.iter().chain(&i.projects).cloned().collect::<BTreeSet<_>>() != chosen {
            self.wake.notify_one();
            return;
        }
        let gone: Vec<String> = i.have.keys().filter(|k| !want.contains_key(*k)).cloned().collect();
        if !gone.is_empty() {
            for k in &gone {
                i.have.remove(k);
                let _ = fs::remove_file(self.place(k));
            }
            self.save(&i);
        }
    }

    async fn fetch(&self, remote: &Arc<Remote>, path: &str, e: &Entry, chosen: &str, so_far: &Progress) -> Result<(), Fault> {
        if e.folder {
            return Ok(());
        }
        let free = fs4::available_space(&self.dir).unwrap_or(0);
        if e.size.saturating_add(self.reserve) > free {
            return Err(Fault::Full);
        }
        let new = self.dir.join("coming");
        let bad = |e: io::Error| if e.kind() == io::ErrorKind::StorageFull { Fault::Full } else { Fault::Failed };
        let mut f = fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&new).map_err(bad)?;
        let mut at = 0;
        while at < e.size {
            if !locked(&self.index).wants(chosen) {
                return Err(Fault::NotFound);
            }
            let ask = Ask::Read { path: path.into(), version: e.version.clone(), offset: at, len: PIECE };
            let (a, d) = remote.ask_with(ask, &[]).await?;
            if a != Answer::Data || d.is_empty() {
                return Err(Fault::Changed);
            }
            io::Write::write_all(&mut f, &d).map_err(bad)?;
            at += d.len() as u64;
            locked(&self.progress).insert(chosen.into(), Progress { done: so_far.done + at, ..so_far.clone() });
            let _ = remote.tell.send(Tell::Kept);
        }
        drop(f);
        fs::rename(&new, self.place(path)).map_err(bad)
    }
}

async fn walk(remote: &Arc<Remote>, p: &Rel, out: &mut Vec<(String, Entry)>) -> Result<(), Fault> {
    let first = match remote.ask(Ask::Stat { path: p.to_string() }).await? {
        Answer::Entry(e) => e,
        _ => return Err(Fault::Failed),
    };
    let mut todo = vec![(p.clone(), first)];
    while let Some((p, e)) = todo.pop() {
        if e.folder {
            match remote.list(&p).await {
                Ok(l) => {
                    for (n, e) in l.iter() {
                        if let Ok(c) = p.join(n) {
                            todo.push((c, e.clone()));
                        }
                    }
                }
                Err(Fault::NotFound) => continue,
                Err(f) => return Err(f),
            }
            if !remote.on() {
                return Err(Fault::Off);
            }
        }
        out.push((p.to_string(), e));
        if out.len() > 50_000 {
            return Err(Fault::TooMuch);
        }
    }
    Ok(())
}

pub fn reserve_for(dir: &Path) -> u64 {
    // A tenth of the disk, but at least half a gigabyte. The test USB lives in memory, so it matters there.
    fs4::total_space(dir).map(|t| (t / 10).max(512 << 20)).unwrap_or(2 << 30)
}
