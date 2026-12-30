//! The shared drive as a normal folder, so every program can use it without knowing.
use crate::{
    file::{Open, Reader, Writer, Writers},
    remote::{Remote, locked},
};
use bmc_drive_core::{
    names::{Rel, fine},
    now_ms,
    proto::{Answer, Ask, Entry, Fault},
};
use fuser::{
    Errno, FileAttr, FileHandle, FileType, FopenFlags, Forget, Generation, INodeNo, InitFlags, KernelConfig, LockOwner, Mode, OpenAccMode, OpenFlags, Owner,
    RenameFlags, SecurityContext, SetAttr, TimeOrNow, WriteFlags,
    asynchronous::{AsyncFilesystem, AttrResponse, DirEntList, DirEntListBuilder, EntryResponse, OpenResponse, ReadResponse, RequestContext, Result, StatfsResponse, WriteData},
};
use std::{
    collections::HashMap,
    ffi::OsStr,
    os::unix::fs::FileExt,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, Ordering},
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};

const TTL: Duration = Duration::from_secs(1);

struct Nodes {
    next: u64,
    /// The path goes once it is deleted, while programs may still hold it.
    path: HashMap<u64, (Option<Rel>, u64)>,
    ino: HashMap<Rel, u64>,
}

struct Handle {
    open: Open,
    writes: bool,
}

pub struct Shared {
    remote: Arc<Remote>,
    nodes: Mutex<Nodes>,
    handles: Mutex<HashMap<u64, Arc<Handle>>>,
    next: AtomicU64,
    writers: Writers,
    /// One at a time, so two programs opening a file together share it.
    opening: tokio::sync::Mutex<()>,
    /// What the kernel may still have in memory, by file.
    cached: Mutex<HashMap<u64, String>>,
    uid: u32,
    gid: u32,
    started: SystemTime,
}

fn no(f: Fault) -> Errno {
    Errno::from_i32(match f {
        Fault::NotFound => libc::ENOENT,
        Fault::Exists => libc::EEXIST,
        Fault::NotEmpty => libc::ENOTEMPTY,
        Fault::IsFolder => libc::EISDIR,
        Fault::NotFolder => libc::ENOTDIR,
        Fault::BadName => libc::EINVAL,
        Fault::Busy => libc::EBUSY,
        Fault::Full => libc::ENOSPC,
        Fault::Changed => libc::ESTALE,
        Fault::SignIn | Fault::WrongAccount => libc::EACCES,
        Fault::DriveGone => libc::ENOMEDIUM,
        Fault::Off => libc::EHOSTDOWN,
        Fault::TooMuch | Fault::Failed => libc::EIO,
    })
}

fn time(ms: i64) -> SystemTime {
    UNIX_EPOCH + Duration::from_millis(ms.max(0) as u64)
}

impl Shared {
    pub fn new(remote: Arc<Remote>) -> Self {
        // SAFETY: these two always work and touch nothing.
        let (uid, gid) = unsafe { (libc::getuid(), libc::getgid()) };
        let root = Rel::root();
        Shared {
            remote,
            nodes: Mutex::new(Nodes { next: 2, path: HashMap::from([(1, (Some(root.clone()), 1))]), ino: HashMap::from([(root, 1)]) }),
            handles: Mutex::default(),
            next: 1.into(),
            writers: Writers::default(),
            opening: Default::default(),
            cached: Mutex::default(),
            uid,
            gid,
            started: SystemTime::now(),
        }
    }

    fn path(&self, ino: INodeNo) -> Result<Rel> {
        locked(&self.nodes).path.get(&ino.0).and_then(|p| p.0.clone()).ok_or(Errno::ENOENT)
    }
    /// A name we couldn't have on the drive isn't there; making one is refused.
    fn child(&self, parent: INodeNo, name: &OsStr) -> Result<Rel> {
        self.path(parent)?.join(name.to_str().ok_or(Errno::EINVAL)?).map_err(no)
    }

    fn node(&self, p: &Rel, looked_up: bool) -> u64 {
        let mut n = locked(&self.nodes);
        let i = match n.ino.get(p) {
            Some(i) => *i,
            None => {
                let i = n.next;
                n.next += 1;
                n.ino.insert(p.clone(), i);
                n.path.insert(i, (Some(p.clone()), 0));
                i
            }
        };
        if looked_up && let Some(x) = n.path.get_mut(&i) {
            x.1 += 1;
        }
        i
    }
    fn node_gone(&self, p: &Rel) {
        let mut n = locked(&self.nodes);
        let below: Vec<Rel> = n.ino.keys().filter(|k| k.starts_with(p)).cloned().collect();
        for k in below {
            if let Some(i) = n.ino.remove(&k)
                && let Some(x) = n.path.get_mut(&i)
            {
                x.0 = None;
            }
        }
    }
    fn node_moved(&self, from: &Rel, to: &Rel) {
        if from == to {
            return;
        }
        self.node_gone(to);
        let mut n = locked(&self.nodes);
        let below: Vec<Rel> = n.ino.keys().filter(|k| k.starts_with(from)).cloned().collect();
        for k in below {
            let Ok(new) = Rel::parse(&format!("{to}{}", &k.as_str()[from.as_str().len()..])) else { continue };
            if let Some(i) = n.ino.remove(&k) {
                n.ino.insert(new.clone(), i);
                if let Some(x) = n.path.get_mut(&i) {
                    x.0 = Some(new);
                }
            }
        }
    }

    fn attr(&self, ino: u64, folder: bool, size: u64, changed: SystemTime) -> FileAttr {
        FileAttr {
            ino: INodeNo(ino),
            size,
            blocks: size.div_ceil(512),
            atime: changed,
            mtime: changed,
            ctime: changed,
            crtime: changed,
            kind: if folder { FileType::Directory } else { FileType::RegularFile },
            perm: if folder { 0o700 } else { 0o600 },
            nlink: if folder { 2 } else { 1 },
            uid: self.uid,
            gid: self.gid,
            rdev: 0,
            blksize: 1 << 17,
            flags: 0,
        }
    }

    async fn look(&self, p: &Rel) -> std::result::Result<Entry, Fault> {
        if p.is_root() {
            return Ok(Entry { name: String::new(), folder: true, size: 0, changed: bmc_drive_core::ms(self.started), version: String::new() });
        }
        // What this laptop is saving right now, before anyone else can see it.
        if let Some(w) = self.writers.get(p) {
            let g = locked(&w.glance).clone();
            if g.fresh || g.busy {
                return Ok(Entry { name: p.name().into(), folder: false, size: g.len, changed: g.changed, version: String::new() });
            }
        }
        self.remote.find(p).await
    }
    fn entry(&self, p: &Rel, e: &Entry, looked_up: bool) -> EntryResponse {
        let a = self.attr(self.node(p, looked_up), e.folder, e.size, time(e.changed));
        EntryResponse::new(TTL, TTL, a, Generation(0))
    }
    fn attr_of(&self, ino: INodeNo, e: &Entry) -> AttrResponse {
        AttrResponse::new(TTL, self.attr(ino.0, e.folder, e.size, time(e.changed)))
    }

    fn hold(&self, open: Open, writes: bool) -> FileHandle {
        let n = self.next.fetch_add(1, Ordering::Relaxed);
        locked(&self.handles).insert(n, Arc::new(Handle { open, writes }));
        FileHandle(n)
    }
    fn handle(&self, h: FileHandle) -> Result<Arc<Handle>> {
        locked(&self.handles).get(&h.0).cloned().ok_or(Errno::EBADF)
    }

    /// A program that will write. Shares the file with others that have it open here.
    async fn writer(&self, p: &Rel, entry: Option<&Entry>, empty: bool) -> std::result::Result<Arc<Writer>, Fault> {
        let w = match self.writers.take(p) {
            Some(w) => w,
            None => {
                let base = entry.map(|e| self.remote.seen(p).unwrap_or_else(|| e.version.clone()));
                let w = Writer::new(self.remote.clone(), p.clone(), entry, base);
                self.writers.put(p.clone(), w.clone());
                w
            }
        };
        if empty && let Err(f) = w.empty().await {
            self.let_go(&w).await;
            return Err(f);
        }
        Ok(w)
    }
    async fn let_go(&self, w: &Arc<Writer>) {
        if self.writers.let_go(w) {
            w.end().await;
        }
    }

    async fn delete(&self, p: &Rel, empty_only: bool) -> std::result::Result<(), Fault> {
        if let Some(w) = self.writers.remove(p)
            && w.delete().await
        {
            self.node_gone(p);
            return Ok(());
        }
        self.remote.ask(Ask::Delete { path: p.to_string(), empty_only }).await?;
        self.remote.touched(p);
        self.remote.unsee(p);
        self.node_gone(p);
        Ok(())
    }
}

impl AsyncFilesystem for Shared {
    async fn init(&self, c: &mut KernelConfig) -> std::io::Result<()> {
        let _ = c.add_capabilities(InitFlags::FUSE_ATOMIC_O_TRUNC | InitFlags::FUSE_PARALLEL_DIROPS);
        let _ = c.set_max_write(1 << 20);
        let _ = c.set_max_readahead(1 << 20);
        let _ = c.set_max_background(64);
        Ok(())
    }

    async fn lookup(&self, _: &RequestContext, parent: INodeNo, name: &OsStr) -> Result<EntryResponse> {
        let p = self.child(parent, name).map_err(|_| Errno::ENOENT)?;
        let e = self.look(&p).await.map_err(no)?;
        Ok(self.entry(&p, &e, true))
    }

    async fn forget(&self, all: &[Forget]) {
        let mut n = locked(&self.nodes);
        for f in all {
            let i = f.ino().0;
            let done = n.path.get_mut(&i).is_some_and(|x| {
                x.1 = x.1.saturating_sub(f.nlookup());
                x.1 == 0 && i != 1
            });
            if done && let Some((p, _)) = n.path.remove(&i) {
                if let Some(p) = p {
                    n.ino.remove(&p);
                }
                locked(&self.cached).remove(&i);
            }
        }
    }

    async fn getattr(&self, _: &RequestContext, ino: INodeNo, h: Option<FileHandle>) -> Result<AttrResponse> {
        // An open file keeps its size even if it was deleted or replaced since.
        if let Some(h) = h
            && let Ok(h) = self.handle(h)
        {
            let e = |size, changed| Entry { name: String::new(), folder: false, size, changed, version: String::new() };
            match &h.open {
                Open::Write(w) => {
                    let g = locked(&w.glance).clone();
                    return Ok(self.attr_of(ino, &e(g.len, g.changed)));
                }
                Open::Read(r) if self.path(ino).is_err() => return Ok(self.attr_of(ino, &e(r.size, now_ms()))),
                _ => {}
            }
        }
        let e = self.look(&self.path(ino)?).await.map_err(no)?;
        Ok(self.attr_of(ino, &e))
    }

    async fn setattr(&self, ctx: &RequestContext, ino: INodeNo, c: SetAttr, h: Option<FileHandle>, _: bool) -> Result<AttrResponse> {
        let held = match h {
            Some(h) => match &self.handle(h)?.open {
                Open::Write(w) => Some(w.clone()),
                _ => None,
            },
            None => None,
        };
        let p = match (self.path(ino), &held) {
            (Ok(p), _) => p,
            (Err(e), None) => return Err(e),
            (Err(_), Some(w)) => w.state.lock().await.path.clone(),
        };
        if let Some(size) = c.size {
            match &held {
                Some(w) => w.resize(size).await.map_err(no)?,
                None => {
                    let e = self.look(&p).await.map_err(no)?;
                    if e.folder {
                        return Err(Errno::EISDIR);
                    }
                    let one = self.opening.lock().await;
                    let w = self.writer(&p, Some(&e), false).await.map_err(no)?;
                    drop(one);
                    let r = async {
                        w.resize(size).await?;
                        w.save().await
                    };
                    let r = r.await;
                    self.let_go(&w).await;
                    r.map_err(no)?;
                }
            }
        }
        if let Some(t) = c.mtime {
            let changed = match t {
                TimeOrNow::SpecificTime(t) => bmc_drive_core::ms(t),
                TimeOrNow::Now => now_ms(),
            };
            let w = held.or_else(|| self.writers.get(&p));
            let mut waiting = false;
            if let Some(w) = &w {
                let busy = locked(&w.glance).busy;
                if busy {
                    w.state.lock().await.changed = Some(changed);
                    locked(&w.glance).changed = changed;
                    waiting = true;
                }
            }
            if !waiting && !p.is_root() {
                let before = self.remote.find(&p).await.map(|e| e.version).ok();
                if let Answer::Entry(e) = self.remote.ask(Ask::SetTime { path: p.to_string(), changed }).await.map_err(no)? {
                    // Only its time changed, so what was open here still counts as this version.
                    if before.is_some() && self.remote.seen(&p) == before {
                        self.remote.saw(&p, &e.version);
                    }
                    if let Some(w) = &w {
                        let mut s = w.state.lock().await;
                        if s.base.is_some() && s.base == before {
                            s.base = Some(e.version.clone());
                        }
                    }
                    self.remote.touched(&p);
                }
            }
        }
        // Owners and permissions don't exist on the drive. Saying no would only upset programs.
        self.getattr(ctx, ino, h).await
    }

    async fn mkdir(&self, _: &RequestContext, parent: INodeNo, name: &OsStr, _: Mode, _: Mode, _: Owner, _: &[SecurityContext<'_>]) -> Result<EntryResponse> {
        let p = self.child(parent, name)?;
        let a = self.remote.ask(Ask::MakeFolder { path: p.to_string() }).await.map_err(no)?;
        self.remote.touched(&p);
        let Answer::Entry(e) = a else { return Err(Errno::EIO) };
        Ok(self.entry(&p, &e, true))
    }

    async fn unlink(&self, _: &RequestContext, parent: INodeNo, name: &OsStr) -> Result<()> {
        self.delete(&self.child(parent, name)?, false).await.map_err(no)
    }
    async fn rmdir(&self, _: &RequestContext, parent: INodeNo, name: &OsStr) -> Result<()> {
        self.delete(&self.child(parent, name)?, true).await.map_err(no)
    }

    async fn rename(&self, _: &RequestContext, parent: INodeNo, name: &OsStr, to_parent: INodeNo, to_name: &OsStr, flags: RenameFlags, _: Option<Owner>) -> Result<()> {
        let (from, to) = (self.child(parent, name)?, self.child(to_parent, to_name)?);
        if !(flags - RenameFlags::RENAME_NOREPLACE).is_empty() {
            return Err(Errno::EINVAL);
        }
        let replace = !flags.contains(RenameFlags::RENAME_NOREPLACE);
        if from == to {
            return Ok(());
        }
        let _one = self.opening.lock().await;
        let mine = self.writers.get(&from).filter(|w| locked(&w.glance).fresh);
        let mut at = to.clone();
        if let Some(w) = &mine {
            // Still being written: it simply goes somewhere else when it is done.
            let there = self.look(&to).await;
            match &there {
                Ok(_) if !replace => return Err(Errno::EEXIST),
                Ok(e) if e.folder => return Err(Errno::EISDIR),
                Err(f) if *f != Fault::NotFound => return Err(no(*f)),
                _ => {}
            }
            let mut s = w.state.lock().await;
            s.path = to.clone();
            s.base = there.ok().map(|e| self.remote.seen(&to).unwrap_or(e.version));
        } else {
            let ask = Ask::Move { from: from.to_string(), to: to.to_string(), replace, base: self.remote.seen(&to) };
            let Answer::Saved { path, entry, .. } = self.remote.ask(ask).await.map_err(no)? else { return Err(Errno::EIO) };
            at = Rel::parse(&path).map_err(no)?;
            self.remote.unsee(&from);
            self.remote.unsee(&to);
            if !entry.folder {
                self.remote.saw(&at, &entry.version);
            }
            self.remote.kept.moved(&from, &at);
        }
        if let Some(old) = self.writers.remove(&to) {
            old.delete().await;
        }
        for (p, w) in self.writers.below(&from) {
            self.writers.remove(&p);
            if let Ok(new) = Rel::parse(&format!("{at}{}", &p.as_str()[from.as_str().len()..])) {
                if mine.is_none() {
                    let mut s = w.state.lock().await;
                    s.path = new.clone();
                    if p == from {
                        s.base = self.remote.seen(&at);
                    }
                }
                self.writers.put(new, w);
            }
        }
        self.remote.touched(&from);
        self.remote.touched(&to);
        self.node_moved(&from, &at);
        Ok(())
    }

    async fn open(&self, _: &RequestContext, ino: INodeNo, flags: OpenFlags, _: bool) -> Result<OpenResponse> {
        let p = self.path(ino)?;
        let writes = flags.acc_mode() != OpenAccMode::O_RDONLY;
        let empty = flags.0 & libc::O_TRUNC != 0;
        let _one = self.opening.lock().await;
        if !writes && let Some(w) = self.writers.take(&p) {
            return Ok(OpenResponse::new(self.hold(Open::Write(w), false), FopenFlags::empty()));
        }
        let e = self.look(&p).await.map_err(no)?;
        if e.folder {
            return Err(Errno::EISDIR);
        }
        if writes {
            if !self.remote.on() {
                return Err(Errno::EROFS); // a copy kept here can be read, not changed
            }
            let w = self.writer(&p, Some(&e), empty).await.map_err(no)?;
            return Ok(OpenResponse::new(self.hold(Open::Write(w), true), FopenFlags::empty()));
        }
        self.remote.saw(&p, &e.version);
        let same = locked(&self.cached).insert(ino.0, e.version.clone()).as_ref() == Some(&e.version);
        let keep = if same { FopenFlags::FOPEN_KEEP_CACHE } else { FopenFlags::empty() };
        let open = match self.remote.kept.file(&p, &e.version) {
            Some(f) => Open::Here(Arc::new(f)),
            None => Open::Read(Reader::new(self.remote.clone(), p, e.version, e.size)),
        };
        Ok(OpenResponse::new(self.hold(open, false), keep))
    }

    async fn create(&self, _: &RequestContext, parent: INodeNo, name: &OsStr, _: Mode, _: Mode, flags: OpenFlags, _: bool, _: Owner, _: &[SecurityContext<'_>]) -> Result<(EntryResponse, OpenResponse)> {
        let p = self.child(parent, name)?;
        if !self.remote.on() {
            return Err(Errno::EROFS);
        }
        let _one = self.opening.lock().await;
        let there = match self.look(&p).await {
            Ok(e) if e.folder => return Err(Errno::EISDIR),
            Ok(_) if flags.0 & libc::O_EXCL != 0 => return Err(Errno::EEXIST),
            Ok(e) => Some(e),
            Err(Fault::NotFound) => None,
            Err(f) => return Err(no(f)),
        };
        let empty = there.is_none() || flags.0 & libc::O_TRUNC != 0;
        let w = self.writer(&p, there.as_ref(), empty).await.map_err(no)?;
        let e = self.look(&p).await.map_err(no)?;
        Ok((self.entry(&p, &e, true), OpenResponse::new(self.hold(Open::Write(w), true), FopenFlags::empty())))
    }

    async fn read(&self, _: &RequestContext, _: INodeNo, h: FileHandle, offset: u64, size: u32, _: OpenFlags, _: Option<LockOwner>) -> Result<ReadResponse> {
        let h = self.handle(h)?;
        let d = match &h.open {
            Open::Read(r) => r.read(offset, size).await.map_err(no)?,
            Open::Write(w) => w.read(offset, size).await.map_err(no)?,
            Open::Here(f) => {
                let f = f.clone();
                let r = tokio::task::spawn_blocking(move || {
                    let mut b = vec![0; size as usize];
                    let mut n = 0;
                    while n < b.len() {
                        match f.read_at(&mut b[n..], offset + n as u64)? {
                            0 => break,
                            m => n += m,
                        }
                    }
                    b.truncate(n);
                    std::io::Result::Ok(b)
                });
                r.await.map_err(|_| Errno::EIO)?.map_err(|_| Errno::EIO)?
            }
            Open::Folder(_) => return Err(Errno::EISDIR),
        };
        Ok(ReadResponse::new(d))
    }

    async fn write(&self, _: &RequestContext, _: INodeNo, h: FileHandle, offset: u64, data: WriteData, _: WriteFlags, _: OpenFlags, _: Option<LockOwner>) -> Result<u32> {
        let h = self.handle(h)?;
        match &h.open {
            Open::Write(w) if h.writes => w.write(offset, &data).await.map_err(no)?,
            _ => return Err(Errno::EBADF),
        }
        Ok(data.len() as u32)
    }

    async fn flush(&self, _: &RequestContext, _: INodeNo, h: FileHandle, _: LockOwner) -> Result<()> {
        let h = self.handle(h)?;
        match &h.open {
            Open::Write(w) if h.writes => w.save().await.map_err(no),
            _ => Ok(()),
        }
    }

    async fn fsync(&self, _: &RequestContext, _: INodeNo, h: FileHandle, _: bool) -> Result<()> {
        match &self.handle(h)?.open {
            Open::Write(w) => w.sync().await.map_err(no),
            _ => Ok(()),
        }
    }

    async fn release(&self, _: INodeNo, h: FileHandle, _: OpenFlags, _: Option<LockOwner>, _: bool) -> Result<()> {
        let gone = locked(&self.handles).remove(&h.0);
        if let Some(Open::Write(w)) = gone.as_deref().map(|h| &h.open) {
            self.let_go(w).await;
        }
        Ok(())
    }

    async fn opendir(&self, _: &RequestContext, ino: INodeNo, _: OpenFlags) -> Result<OpenResponse> {
        let p = self.path(ino)?;
        let mut all = (*self.remote.list(&p).await.map_err(no)?).clone();
        for (name, g) in self.writers.fresh_in(&p) {
            if g.fresh || g.busy {
                all.insert(name.clone(), Entry { name, folder: false, size: g.len, changed: g.changed, version: String::new() });
            }
        }
        let mut all: Vec<_> = all.into_iter().filter(|(n, _)| fine(n)).collect();
        all.sort_by(|a, b| a.0.cmp(&b.0));
        Ok(OpenResponse::new(self.hold(Open::Folder(Arc::new(all)), false), FopenFlags::empty()))
    }

    async fn readdir(&self, _: &RequestContext, ino: INodeNo, h: FileHandle, offset: u64, mut out: DirEntListBuilder) -> Result<DirEntList> {
        let h = self.handle(h)?;
        let Open::Folder(all) = &h.open else { return Err(Errno::ENOTDIR) };
        let dots = [(".", ino, FileType::Directory), ("..", INodeNo(1), FileType::Directory)];
        for (i, (n, ino, k)) in dots.into_iter().enumerate().skip(offset as usize) {
            if out.add(i as u64 + 1, n, ino, k).is_err() {
                return Ok(out.build());
            }
        }
        for (i, (n, e)) in all.iter().enumerate().skip((offset as usize).saturating_sub(2)) {
            let k = if e.folder { FileType::Directory } else { FileType::RegularFile };
            // The number here is only for show; the real one comes when it is looked up.
            if out.add(i as u64 + 3, n, INodeNo(u64::MAX - i as u64), k).is_err() {
                break;
            }
        }
        Ok(out.build())
    }

    async fn releasedir(&self, _: INodeNo, h: FileHandle, _: OpenFlags) -> Result<()> {
        locked(&self.handles).remove(&h.0);
        Ok(())
    }

    async fn statfs(&self, _: &RequestContext, _: INodeNo) -> Result<StatfsResponse> {
        let (total, free) = self.remote.room();
        let mut s = StatfsResponse::default();
        (s.frsize, s.bsize, s.namelen) = (4096, 1 << 17, 240);
        (s.blocks, s.bfree, s.bavail) = (total / 4096, free / 4096, free / 4096);
        Ok(s)
    }
}
