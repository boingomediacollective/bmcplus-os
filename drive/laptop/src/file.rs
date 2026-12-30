//! Open files: reading ahead, and sending writes as they are made.
use crate::remote::{Remote, Tell, locked};
use bmc_drive_core::{
    names::Rel,
    proto::{Answer, Ask, Entry, Fault, PIECE, Version},
};
use std::{
    collections::{BTreeMap, HashMap},
    sync::{
        Arc, Mutex,
        atomic::{AtomicU32, Ordering},
    },
};
use tokio::{sync::OnceCell, task::JoinSet};

/// Small enough to jump around in a video quickly, many at once to fill a fast line.
const READ: u64 = 256 << 10;
const AHEAD: u64 = 24;
const SENDING: usize = 8;

type Piece = Arc<OnceCell<Result<Arc<Vec<u8>>, Fault>>>;

pub struct Reader {
    remote: Arc<Remote>,
    path: Rel,
    pub version: Version,
    pub size: u64,
    pieces: Mutex<Pieces>,
}
#[derive(Default)]
struct Pieces {
    have: BTreeMap<u64, Piece>,
    next: u64,
    /// How far to read ahead: grows while reading goes straight on.
    ahead: u64,
}

impl Reader {
    pub fn new(remote: Arc<Remote>, path: Rel, version: Version, size: u64) -> Arc<Self> {
        Arc::new(Reader { remote, path, version, size, pieces: Mutex::default() })
    }

    fn piece(self: &Arc<Self>, n: u64) -> Piece {
        let mut p = locked(&self.pieces);
        if let Some(c) = p.have.get(&n) {
            // A piece that failed is asked for again.
            if !matches!(c.get(), Some(Err(_))) {
                return c.clone();
            }
        }
        let cell: Piece = Arc::default();
        p.have.insert(n, cell.clone());
        drop(p);
        let (me, c) = (self.clone(), cell.clone());
        tokio::spawn(async move {
            c.get_or_init(|| me.fetch(n)).await;
        });
        cell
    }

    async fn fetch(&self, n: u64) -> Result<Arc<Vec<u8>>, Fault> {
        let ask = Ask::Read { path: self.path.to_string(), version: self.version.clone(), offset: n * READ, len: READ as u32 };
        match self.remote.ask_with(ask, &[]).await? {
            (Answer::Data, d) if d.len() as u64 == READ.min(self.size - n * READ) => Ok(Arc::new(d)),
            _ => Err(Fault::Changed),
        }
    }

    pub async fn read(self: &Arc<Self>, offset: u64, len: u32) -> Result<Vec<u8>, Fault> {
        let end = (offset + len as u64).min(self.size);
        if offset >= end {
            return Ok(vec![]);
        }
        let (first, last) = (offset / READ, (end - 1) / READ);
        let ahead = {
            let mut p = locked(&self.pieces);
            // The kernel asks for neighbouring parts at once, so "straight on" is judged loosely.
            let on = offset <= p.next + 2 * READ && offset + 4 * READ >= p.next;
            p.ahead = if on { (p.ahead * 2).clamp(1, AHEAD) } else { 0 };
            p.next = if on { p.next.max(end) } else { end };
            p.have.retain(|n, _| *n + 4 >= first && *n <= last + AHEAD);
            p.ahead
        };
        let top = (self.size - 1) / READ;
        let wanted: Vec<Piece> = (first..=last).map(|n| self.piece(n)).collect();
        for n in last + 1..=(last + ahead).min(top) {
            self.piece(n);
        }
        let mut out = Vec::with_capacity((end - offset) as usize);
        for (n, c) in (first..=last).zip(wanted) {
            let d = c.get_or_init(|| self.fetch(n)).await.clone()?;
            let from = offset.saturating_sub(n * READ) as usize;
            let to = (end - n * READ).min(READ) as usize;
            out.extend_from_slice(&d[from.min(d.len())..to.min(d.len())]);
        }
        Ok(out)
    }
}

struct Upload {
    stage: String,
    /// Waiting to go, one stretch at a time.
    hold: Vec<u8>,
    hold_at: u64,
    sending: JoinSet<Result<(), Fault>>,
    ranges: Vec<(u64, u64)>,
    failed: Option<Fault>,
}

pub struct State {
    pub path: Rel,
    /// What the next save is based on.
    pub base: Option<Version>,
    pub len: u64,
    pub changed: Option<i64>,
    pub deleted: bool,
    /// Not on the drive yet, so only this laptop can see it.
    pub fresh: bool,
    up: Option<Upload>,
    reader: Option<Arc<Reader>>,
}

/// A file open for writing. Every program that has it open here shares this one.
pub struct Writer {
    remote: Arc<Remote>,
    pub state: tokio::sync::Mutex<State>,
    pub open: AtomicU32,
    /// Copied out of `state` for looking without waiting.
    pub glance: Mutex<Glance>,
}
#[derive(Clone)]
pub struct Glance {
    pub len: u64,
    pub changed: i64,
    pub fresh: bool,
    pub busy: bool,
}

impl Writer {
    pub fn new(remote: Arc<Remote>, path: Rel, now: Option<&Entry>, base: Option<Version>) -> Arc<Self> {
        let len = now.map_or(0, |e| e.size);
        let reader = now.map(|e| Reader::new(remote.clone(), path.clone(), e.version.clone(), e.size));
        let changed = now.map_or_else(bmc_drive_core::now_ms, |e| e.changed);
        Arc::new(Writer {
            remote,
            state: tokio::sync::Mutex::new(State { path, base, len, changed: None, deleted: false, fresh: now.is_none(), up: None, reader }),
            open: AtomicU32::new(1),
            glance: Mutex::new(Glance { len, changed, fresh: now.is_none(), busy: false }),
        })
    }

    fn look(&self, s: &State) {
        let mut g = locked(&self.glance);
        if s.len != g.len || s.up.is_some() {
            g.changed = s.changed.unwrap_or_else(bmc_drive_core::now_ms);
        }
        (g.len, g.fresh, g.busy) = (s.len, s.fresh, s.up.is_some());
    }

    /// Start an upload if there isn't one. `keep`: from what the file holds now.
    async fn start<'a>(&self, s: &'a mut State, keep: bool) -> Result<&'a mut Upload, Fault> {
        if s.up.is_none() {
            let keep = keep && !s.fresh && s.len > 0;
            let Answer::Stage(stage) = self.remote.save(Ask::Begin { path: s.path.to_string(), keep }).await? else { return Err(Fault::Failed) };
            s.up = Some(Upload { stage, hold: vec![], hold_at: 0, sending: JoinSet::new(), ranges: vec![], failed: None });
        }
        Ok(s.up.as_mut().expect("just made"))
    }

    pub async fn empty(&self) -> Result<(), Fault> {
        self.resize(0).await
    }

    pub async fn resize(&self, len: u64) -> Result<(), Fault> {
        let mut s = self.state.lock().await;
        if len == s.len && s.up.is_some() {
            return Ok(());
        }
        let had = s.up.is_some();
        self.start(&mut s, len > 0).await?;
        if had {
            self.settle(&mut s).await?;
        }
        if had || len > 0 {
            let stage = s.up.as_ref().expect("started").stage.clone();
            self.remote.save(Ask::Resize { stage, len }).await?;
        }
        s.len = len;
        self.look(&s);
        Ok(())
    }

    pub async fn write(&self, offset: u64, data: &[u8]) -> Result<(), Fault> {
        let mut s = self.state.lock().await;
        self.start(&mut s, true).await?;
        let up = s.up.as_mut().expect("started");
        let straight_on = !up.hold.is_empty() && up.hold_at + up.hold.len() as u64 == offset;
        if !straight_on || up.hold.len() + data.len() > PIECE {
            self.post(&mut s).await?;
        }
        let up = s.up.as_mut().expect("started");
        if up.hold.is_empty() {
            up.hold_at = offset;
        }
        up.hold.extend_from_slice(data);
        let full = up.hold.len() >= PIECE;
        let end = offset + data.len() as u64;
        s.len = s.len.max(end);
        if full {
            self.post(&mut s).await?;
        }
        self.look(&s);
        Ok(())
    }

    /// Send off what is held, without waiting for it to arrive.
    async fn post(&self, s: &mut State) -> Result<(), Fault> {
        let Some(up) = s.up.as_mut() else { return Ok(()) };
        if up.hold.is_empty() {
            return Ok(());
        }
        let data = std::mem::take(&mut up.hold);
        let (a, b) = (up.hold_at, up.hold_at + data.len() as u64);
        // Two writes to one spot must land in order.
        if up.ranges.iter().any(|(x, y)| a < *y && *x < b) {
            drain(up, 0).await;
            up.ranges.clear();
        }
        drain(up, SENDING - 1).await;
        if let Some(f) = up.failed {
            return Err(f);
        }
        if up.sending.is_empty() {
            up.ranges.clear();
        }
        up.ranges.push((a, b));
        let (remote, stage) = (self.remote.clone(), up.stage.clone());
        up.sending.spawn(async move { remote.ask_with(Ask::Write { stage, offset: a }, &data).await.map(|_| ()) });
        Ok(())
    }

    async fn settle(&self, s: &mut State) -> Result<(), Fault> {
        self.post(s).await?;
        if let Some(up) = s.up.as_mut() {
            drain(up, 0).await;
            up.ranges.clear();
            if let Some(f) = up.failed {
                return Err(f);
            }
        }
        Ok(())
    }

    pub async fn read(&self, offset: u64, len: u32) -> Result<Vec<u8>, Fault> {
        let mut s = self.state.lock().await;
        if s.up.is_none() {
            let r = s.reader.clone();
            drop(s);
            return match r {
                Some(r) => r.read(offset, len).await,
                None => Ok(vec![]),
            };
        }
        self.settle(&mut s).await?;
        let stage = s.up.as_ref().expect("checked").stage.clone();
        drop(s);
        let mut out = Vec::new();
        while out.len() < len as usize {
            let ask = Ask::ReadStage { stage: stage.clone(), offset: offset + out.len() as u64, len: (len - out.len() as u32).min(PIECE as u32) };
            match self.remote.ask_with(ask, &[]).await? {
                (Answer::Data, d) if d.is_empty() => break,
                (Answer::Data, d) => out.extend_from_slice(&d),
                _ => return Err(Fault::Failed),
            }
        }
        Ok(out)
    }

    pub async fn sync(&self) -> Result<(), Fault> {
        let mut s = self.state.lock().await;
        self.settle(&mut s).await
    }

    /// Someone closed it: put it in place, so the other person sees it whole.
    pub async fn save(&self) -> Result<(), Fault> {
        let mut s = self.state.lock().await;
        // Deleted while open: programs may go on using it until they let go, but it is never saved.
        if s.up.is_none() || s.deleted {
            return Ok(());
        }
        self.settle(&mut s).await?;
        let up = s.up.as_ref().expect("checked");
        let ask = Ask::Commit { stage: up.stage.clone(), path: s.path.to_string(), base: s.base.clone(), changed: s.changed };
        let Answer::Saved { path, entry, .. } = self.remote.save(ask).await? else { return Err(Fault::Failed) };
        s.up = None;
        let path = Rel::parse(&path)?;
        self.remote.saw(&path, &entry.version);
        self.remote.touched(&path);
        self.remote.touched(&s.path);
        s.reader = Some(Reader::new(self.remote.clone(), path.clone(), entry.version.clone(), entry.size));
        (s.path, s.base, s.fresh, s.len, s.changed) = (path, Some(entry.version), false, entry.size, None);
        {
            let mut g = locked(&self.glance);
            g.changed = entry.changed;
        }
        self.look(&s);
        Ok(())
    }

    fn drop_upload(&self, s: &mut State) {
        if let Some(up) = s.up.take() {
            let (remote, stage) = (self.remote.clone(), up.stage);
            tokio::spawn(async move { remote.ask(Ask::Abort { stage }).await });
        }
    }

    /// The last program let go. Anything still unsaved had an error at closing.
    pub async fn end(&self) {
        let mut s = self.state.lock().await;
        if s.up.is_some() && !s.deleted {
            let _ = self.remote.tell.send(Tell::Unsaved(s.path.to_string()));
        }
        self.drop_upload(&mut s);
    }

    pub async fn delete(&self) -> bool {
        let mut s = self.state.lock().await;
        s.deleted = true;
        s.fresh
    }
}

async fn drain(up: &mut Upload, to: usize) {
    while up.sending.len() > to {
        match up.sending.join_next().await {
            Some(Ok(Err(f))) => up.failed = Some(f),
            Some(Err(_)) => up.failed = Some(Fault::Failed),
            _ => {}
        }
    }
}

#[derive(Clone)]
pub enum Open {
    Read(Arc<Reader>),
    /// The copy on this laptop.
    Here(Arc<std::fs::File>),
    Write(Arc<Writer>),
    Folder(Arc<Vec<(String, Entry)>>),
}

/// Files open for writing, by where they are.
#[derive(Default)]
pub struct Writers(Mutex<HashMap<Rel, Arc<Writer>>>);
impl Writers {
    pub fn get(&self, p: &Rel) -> Option<Arc<Writer>> {
        locked(&self.0).get(p).cloned()
    }
    /// Counts one more use of it.
    pub fn take(&self, p: &Rel) -> Option<Arc<Writer>> {
        let w = locked(&self.0);
        let w = w.get(p)?;
        w.open.fetch_add(1, Ordering::SeqCst);
        Some(w.clone())
    }
    pub fn put(&self, p: Rel, w: Arc<Writer>) {
        locked(&self.0).insert(p, w);
    }
    /// True for the last one.
    pub fn let_go(&self, w: &Arc<Writer>) -> bool {
        let mut all = locked(&self.0);
        let last = w.open.fetch_sub(1, Ordering::SeqCst) == 1;
        if last {
            all.retain(|_, x| !Arc::ptr_eq(x, w));
        }
        last
    }
    pub fn remove(&self, p: &Rel) -> Option<Arc<Writer>> {
        locked(&self.0).remove(p)
    }
    pub fn below(&self, p: &Rel) -> Vec<(Rel, Arc<Writer>)> {
        locked(&self.0).iter().filter(|(k, _)| k.starts_with(p)).map(|(k, w)| (k.clone(), w.clone())).collect()
    }
    /// New files in a folder that only this laptop knows about so far.
    pub fn fresh_in(&self, folder: &Rel) -> Vec<(String, Glance)> {
        let all = locked(&self.0);
        all.iter().filter(|(k, _)| k.parent() == *folder && !k.is_root()).map(|(k, w)| (k.name().to_owned(), locked(&w.glance).clone())).collect()
    }
}
