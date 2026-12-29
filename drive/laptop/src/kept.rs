//! "Keep on this laptop": copies of chosen files and folders, for when the drive is off.
use crate::remote::{Remote, Tell, away, locked};
use bmc_drive_core::{
    names::Rel,
    proto::{Answer, Ask, Entry, Fault},
};
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeMap, HashMap},
    fs, io,
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
    time::Duration,
};
use tokio::sync::Notify;

const PIECE: u32 = 1 << 20;

#[derive(Default, Serialize, Deserialize)]
struct Index {
    /// What the person chose.
    chosen: Vec<String>,
    /// What is here, by path.
    have: BTreeMap<String, Entry>,
}

#[derive(Clone, Debug, Serialize, PartialEq)]
pub struct Progress {
    pub path: String,
    pub total: u64,
    pub done: u64,
    /// "", "copying", "room" (not enough on this laptop) or "waiting" (the drive is off).
    pub state: &'static str,
}

pub struct Kept {
    dir: PathBuf,
    index: Mutex<Index>,
    progress: Mutex<HashMap<String, Progress>>,
    wake: Notify,
    /// Always left free on the laptop.
    reserve: u64,
}

impl Kept {
    pub fn open(dir: PathBuf, reserve: u64) -> io::Result<Self> {
        fs::DirBuilder::new().recursive(true).mode(0o700).create(dir.join("files"))?;
        let index = fs::read(dir.join("index.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        Ok(Kept { dir, index: Mutex::new(index), progress: Mutex::default(), wake: Notify::new(), reserve })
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
        } else {
            locked(&self.progress).remove(p.as_str());
        }
        self.save(&i);
        drop(i);
        self.wake.notify_one();
    }
    pub fn moved(&self, from: &Rel, to: &Rel) {
        let mut i = locked(&self.index);
        let mut any = false;
        for c in &mut i.chosen {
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
        locked(&self.progress).clear();
        self.save(&i);
    }

    pub fn progress(&self) -> Vec<Progress> {
        let i = locked(&self.index);
        let p = locked(&self.progress);
        i.chosen.iter().map(|c| p.get(c).cloned().unwrap_or(Progress { path: c.clone(), total: 0, done: 0, state: "waiting" })).collect()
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
                        Ok(Tell::Changed(_)) if !locked(&me.index).chosen.is_empty() => {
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
        let chosen = locked(&self.index).chosen.clone();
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
            let total = mine.iter().map(|(_, e)| e.size).sum();
            let mut now = Progress { path: c.clone(), total, done: 0, state: "copying" };
            for (path, e) in mine {
                let have = locked(&self.index).have.get(&path).is_some_and(|h| h.version == e.version && h.folder == e.folder);
                if !have {
                    locked(&self.progress).insert(c.clone(), now.clone());
                    match self.fetch(remote, &path, &e, c, &now).await {
                        Ok(()) => {
                            let mut i = locked(&self.index);
                            if !i.chosen.contains(c) {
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
        if i.chosen != chosen {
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
            if !locked(&self.index).chosen.iter().any(|c| c == chosen) {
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
