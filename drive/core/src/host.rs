//! The PC's side. Knows its linked laptops, one folder, and answers nothing else.
use crate::{
    account::Accounts,
    backup,
    hex, link,
    names::{self, Rel},
    net::Net,
    now_ms,
    proto::{self, Answer, Ask, BIGGEST_REQUEST, Event, Fault, LinkAnswer, LinkAsk, PIECE, Request},
    random,
    store::{Store, Who},
};
use anyhow::{Result, ensure};
use iroh::{
    Endpoint, EndpointId, SecretKey,
    endpoint::{Connection, Incoming, IncomingAddr, RecvStream, SendStream},
};
use notify::Watcher;
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeSet, HashMap, VecDeque},
    path::{Path, PathBuf},
    sync::{Arc, Mutex, MutexGuard},
    time::{Duration, Instant},
};
use tokio::{
    io::AsyncReadExt,
    sync::{OnceCell, Semaphore, broadcast, mpsc},
    task::JoinHandle,
    time::timeout,
};

pub const NOT_LINKED: u32 = 1;
pub const PAUSED: u32 = 2;
const MOST_LINKED: usize = 16;
const MOST_CODES: usize = 4;
const REMEMBERED: usize = 1024;
const BACKUP_QUIET: Duration = Duration::from_secs(if cfg!(feature = "pretend") { 2 } else { 60 });
const BACKUP_LATEST: Duration = Duration::from_secs(15 * 60);

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Linked {
    pub id: String,
    pub laptop: String,
    pub person: String,
    /// The BMC+ account it was first used with. No other one works on it.
    pub account: Option<String>,
    pub linked: i64,
    pub seen: i64,
    /// Which lasting code it came with, so a test USB that forgets takes its old place.
    pub code: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Code {
    pub code: String,
    pub person: String,
    pub until: i64,
    /// Works again and again until then, for a test USB.
    pub lasting: bool,
}

/// Everything that is remembered between starts.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Saved {
    pub key: String,
    pub name: String,
    pub place: Option<PathBuf>,
    pub drive: Option<String>,
    pub linked: Vec<Linked>,
    pub codes: Vec<Code>,
    /// The second drive's folder and its name tag.
    #[serde(default)]
    pub backup: Option<(PathBuf, String)>,
}

impl Saved {
    pub fn fresh(name: &str) -> Self {
        Saved { key: hex(&random::<32>()), name: name.into(), place: None, drive: None, linked: vec![], codes: vec![], backup: None }
    }
    fn secret(&self) -> Result<SecretKey> {
        ensure!(self.key.len() == 64 && self.key.is_ascii(), "broken key");
        let mut k = [0u8; 32];
        for (i, b) in k.iter_mut().enumerate() {
            *b = u8::from_str_radix(&self.key[2 * i..2 * i + 2], 16)?;
        }
        Ok(SecretKey::from_bytes(&k))
    }
}

/// What the window needs to hear about.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub enum Notice {
    Save(Box<SavedLists>),
    Here(Vec<String>),
    /// The drive was plugged in or pulled out.
    Drive(bool),
    Linked { laptop: String, person: String },
    Backup(Backup),
}
/// How the second drive is doing.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub enum Backup {
    /// Not plugged in.
    Away,
    Copying,
    /// Filling a new shared drive from it.
    Filling,
    /// Everything is on it, as of then.
    Done(i64),
    Full,
    Trouble,
}
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SavedLists {
    pub linked: Vec<Linked>,
    pub codes: Vec<Code>,
}

struct Visit {
    laptop: String,
    person: String,
    conn: Connection,
    /// Until when the BMC+ sign-in counts.
    good_until: Option<Instant>,
}

type Replays = (HashMap<(String, u64), Arc<OnceCell<Answer>>>, VecDeque<(String, u64)>);

struct Inner {
    net: Net,
    accounts: Arc<dyn Accounts>,
    name: String,
    place: Option<(PathBuf, String)>,
    endpoint: Endpoint,
    store: Mutex<Option<Arc<Store>>>,
    lists: Mutex<SavedLists>,
    meetings: Mutex<HashMap<String, JoinHandle<()>>>,
    visits: Mutex<HashMap<u64, Visit>>,
    replays: Mutex<Replays>,
    events: broadcast::Sender<Event>,
    notices: mpsc::UnboundedSender<Notice>,
    paused: std::sync::atomic::AtomicBool,
    backup: Option<(PathBuf, String)>,
    backup_said: Mutex<Option<Backup>>,
    /// Held while the second drive is in use.
    copying: Mutex<()>,
    halt: std::sync::atomic::AtomicBool,
}

#[derive(Clone)]
pub struct Host(Arc<Inner>);

fn locked<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

impl Host {
    pub async fn start(saved: Saved, net: Net, accounts: Arc<dyn Accounts>) -> Result<(Host, mpsc::UnboundedReceiver<Notice>)> {
        let endpoint = net.endpoint(saved.secret()?, proto::DRIVE).await?;
        let (notices, hear) = mpsc::unbounded_channel();
        let host = Host(Arc::new(Inner {
            net,
            accounts,
            name: saved.name,
            place: saved.place.zip(saved.drive),
            endpoint,
            store: Mutex::default(),
            lists: Mutex::new(SavedLists { linked: saved.linked, codes: vec![] }),
            meetings: Mutex::default(),
            visits: Mutex::default(),
            replays: Mutex::default(),
            events: broadcast::channel(512).0,
            notices,
            paused: false.into(),
            backup: saved.backup,
            backup_said: Mutex::default(),
            copying: Mutex::default(),
            halt: false.into(),
        }));
        for c in saved.codes {
            host.meet(c);
        }
        tokio::spawn(host.clone().mind_the_drive());
        tokio::spawn(host.clone().mind_the_backup());
        tokio::spawn(host.clone().accept(host.0.endpoint.clone()));
        Ok((host, hear))
    }

    pub fn id(&self) -> EndpointId {
        self.0.endpoint.id()
    }

    pub async fn stop(&self) {
        for (_, m) in locked(&self.0.meetings).drain() {
            m.abort();
        }
        self.0.halt.store(true, std::sync::atomic::Ordering::SeqCst);
        self.0.endpoint.close().await;
        locked(&self.0.store).take();
    }

    /// Stop sharing without forgetting anyone, and let go of the drive so it can be unplugged.
    pub fn pause(&self, on: bool) {
        self.0.paused.store(on, std::sync::atomic::Ordering::SeqCst);
        self.0.halt.store(on, std::sync::atomic::Ordering::SeqCst);
        if on {
            drop(locked(&self.0.copying)); // a copy under way stops within a moment
            for v in locked(&self.0.visits).values() {
                v.conn.close(PAUSED.into(), b"paused");
            }
            locked(&self.0.store).take();
        } else {
            self.look_for_drive();
        }
    }
    fn paused(&self) -> bool {
        self.0.paused.load(std::sync::atomic::Ordering::SeqCst)
    }

    pub fn empty_trash(&self) -> Result<(), Fault> {
        self.store()?.empty_trash()
    }

    fn store(&self) -> Result<Arc<Store>, Fault> {
        locked(&self.0.store).clone().ok_or(Fault::DriveGone)
    }

    fn note(&self, n: Notice) {
        let _ = self.0.notices.send(n);
    }
    fn save(&self, lists: &SavedLists) {
        self.note(Notice::Save(Box::new(lists.clone())));
    }

    // The drive

    async fn mind_the_drive(self) {
        let mut turn = 0u32;
        loop {
            if self.0.endpoint.is_closed() {
                return;
            }
            let me = self.clone();
            let _ = tokio::task::spawn_blocking(move || {
                me.look_for_drive();
                if let Ok(s) = me.store() {
                    if turn.is_multiple_of(1200) {
                        s.tidy();
                    } else {
                        s.save();
                    }
                }
            })
            .await;
            turn = turn.wrapping_add(1);
            tokio::time::sleep(Duration::from_secs(3)).await;
        }
    }

    fn look_for_drive(&self) {
        let Some((place, id)) = &self.0.place else { return };
        let here = !self.paused() && Store::identify(place).as_ref() == Some(id) && !backup::waiting(place);
        let mut store = locked(&self.0.store);
        if here == store.is_some() {
            return;
        }
        if here {
            let events = self.0.events.clone();
            match Store::open(place, id, move |e| {
                let _ = events.send(e);
            }) {
                Ok(s) => {
                    let s = Arc::new(s);
                    self.watch(&s);
                    *store = Some(s);
                }
                Err(e) => {
                    log::warn!("opening the drive: {e}");
                    return;
                }
            }
        } else {
            store.take();
        }
        drop(store);
        self.note(Notice::Drive(here));
        let _ = self.0.events.send(Event::Here { people: self.people(), plugged: here });
        let _ = self.0.events.send(Event::Changed { folder: String::new() });
    }

    // The second drive

    fn say_backup(&self, b: Backup) {
        let mut said = locked(&self.0.backup_said);
        if *said != Some(b) {
            *said = Some(b);
            self.note(Notice::Backup(b));
        }
    }

    /// Copies a while after the last change, at least every quarter hour while there are changes, and
    /// looks everything over whenever a drive comes back and once a day.
    async fn mind_the_backup(self) {
        let Some((place, id)) = self.0.backup.clone() else { return };
        let mut hear = self.0.events.subscribe();
        let (mut last_change, mut first_change) = (None::<Instant>, None::<Instant>);
        let mut looked = Instant::now();
        let mut was_here = false;
        loop {
            tokio::time::sleep(Duration::from_secs(1)).await;
            if self.0.endpoint.is_closed() {
                return;
            }
            loop {
                match hear.try_recv() {
                    Ok(Event::Changed { .. } | Event::Anything) | Err(broadcast::error::TryRecvError::Lagged(_)) => {
                        last_change = Some(Instant::now());
                        first_change = first_change.or(last_change);
                    }
                    Ok(_) => {}
                    Err(_) => break,
                }
            }
            if self.paused() {
                was_here = false;
                continue;
            }
            let (Some((from, of)), p, i) = (self.0.place.clone(), place.clone(), id.clone()) else { return };
            let f = from.clone();
            let (here, filling) = tokio::task::spawn_blocking(move || (backup::read(&p).is_some_and(|m| m.id == i), backup::waiting(&f))).await.unwrap_or_default();
            if !here {
                was_here = false;
                self.say_backup(Backup::Away);
                continue;
            }
            let due = !was_here
                || looked.elapsed() > Duration::from_secs(24 * 60 * 60)
                || last_change.is_some_and(|t| t.elapsed() > BACKUP_QUIET)
                || first_change.is_some_and(|t| t.elapsed() > BACKUP_LATEST);
            if !due && !filling || !filling && self.store().is_err() {
                continue;
            }
            let (me, to) = (self.clone(), place.clone());
            self.say_backup(if filling { Backup::Filling } else { Backup::Copying });
            let r = tokio::task::spawn_blocking(move || {
                let _busy = locked(&me.0.copying);
                if filling { backup::fill(&from, &of, &to, &me.0.halt) } else { backup::copy(&from, &of, &to, &me.0.halt) }
            })
            .await
            .unwrap_or_else(|e| Err(std::io::Error::other(e)));
            looked = Instant::now();
            (last_change, first_change) = (None, None);
            was_here = !filling;
            if filling && r.as_ref().is_ok_and(|r| r.full || r.missed > 0) {
                tokio::time::sleep(Duration::from_secs(20)).await;
            }
            match r {
                Ok(r) if r.full => self.say_backup(Backup::Full),
                Ok(r) => {
                    self.say_backup(Backup::Done(now_ms()));
                    if r.missed > 0 {
                        first_change = Some(Instant::now()); // try those again in a while
                    }
                }
                Err(e) if e.kind() == std::io::ErrorKind::Interrupted => was_here = false,
                Err(e) => {
                    log::warn!("backup: {e}");
                    self.say_backup(Backup::Trouble);
                    first_change = Some(Instant::now());
                    tokio::time::sleep(Duration::from_secs(20)).await;
                }
            }
        }
    }

    /// Changes made on the PC itself.
    fn watch(&self, store: &Arc<Store>) {
        let (tx, rx) = std::sync::mpsc::channel::<PathBuf>();
        let root = store.files_folder();
        let set = notify::Config::default().with_follow_symlinks(false);
        let w = notify::RecommendedWatcher::new(
            move |e: notify::Result<notify::Event>| {
                if let Ok(e) = e
                    && !e.kind.is_access()
                {
                    for p in e.paths {
                        let _ = tx.send(p);
                    }
                }
            },
            set,
        );
        let Ok(mut w) = w.inspect_err(|e| log::warn!("watching: {e}")) else { return };
        if let Err(e) = w.watch(&root, notify::RecursiveMode::Recursive) {
            log::warn!("watching: {e}");
            return;
        }
        let events = self.0.events.clone();
        let alive = Arc::downgrade(store);
        std::thread::spawn(move || {
            let _w = w;
            while alive.strong_count() > 0 {
                let Ok(first) = rx.recv_timeout(Duration::from_secs(2)) else { continue };
                std::thread::sleep(Duration::from_millis(300));
                let folders: BTreeSet<String> = std::iter::once(first).chain(rx.try_iter()).filter_map(|p| folder_of(&root, &p)).collect();
                if folders.len() > 64 {
                    let _ = events.send(Event::Anything);
                } else {
                    for folder in folders {
                        let _ = events.send(Event::Changed { folder });
                    }
                }
            }
        });
    }

    // Linking

    pub fn make_code(&self, person: &str, lasting: bool) -> Result<String> {
        let life = if lasting { 7 * 24 * 60 * 60 * 1000 } else { 15 * 60 * 1000 };
        let c = Code { code: link::fresh_code(), person: names::plain_person(person), until: now_ms() + life, lasting };
        let code = c.code.clone();
        ensure!(locked(&self.0.lists).codes.len() < MOST_CODES, "too many codes at once");
        self.meet(c);
        self.save(&locked(&self.0.lists));
        Ok(code)
    }

    pub fn drop_code(&self, code: &str) {
        if let Some(m) = locked(&self.0.meetings).remove(code) {
            m.abort();
        }
        let mut l = locked(&self.0.lists);
        l.codes.retain(|c| c.code != code);
        self.save(&l);
    }

    fn meet(&self, c: Code) {
        if c.until <= now_ms() {
            return;
        }
        locked(&self.0.lists).codes.push(c.clone());
        let me = self.clone();
        let code = c.code.clone();
        let task = tokio::spawn(async move {
            let left = Duration::from_millis((c.until - now_ms()).max(0) as u64);
            loop {
                match timeout(left, me.meeting(&c)).await {
                    Ok(Err(e)) if now_ms() < c.until => {
                        log::warn!("linking: {e}");
                        tokio::time::sleep(Duration::from_secs(10)).await;
                    }
                    _ => break,
                }
            }
            me.drop_code(&c.code);
        });
        locked(&self.0.meetings).insert(code, task);
    }

    /// Ends once the code is used up.
    async fn meeting(&self, c: &Code) -> Result<()> {
        let code = c.code.clone();
        let m = Arc::new(tokio::task::spawn_blocking(move || link::meeting(&code)).await??);
        let ep = self.0.net.endpoint(m.key.clone(), proto::LINK).await?;
        let _shut = Shut(ep.clone());
        let slots = Arc::new(Semaphore::new(8));
        let (done, mut used) = mpsc::channel::<()>(1);
        loop {
            let incoming = tokio::select! {
                i = ep.accept() => i,
                _ = used.recv() => return Ok(()),
            };
            let Some(incoming) = incoming else { anyhow::bail!("closed") };
            let Some(incoming) = proven(incoming) else { continue };
            let Ok(slot) = slots.clone().try_acquire_owned() else {
                incoming.refuse();
                continue;
            };
            let (me, m, c, done) = (self.clone(), m.clone(), c.clone(), done.clone());
            tokio::spawn(async move {
                let _slot = slot;
                match timeout(Duration::from_secs(20), me.greet(incoming, &m, &c)).await {
                    Ok(Ok(true)) if !c.lasting => {
                        let _ = done.send(()).await;
                    }
                    Ok(Err(e)) => log::info!("linking: {e}"),
                    _ => {}
                }
            });
        }
    }

    async fn greet(&self, incoming: Incoming, m: &link::Meeting, c: &Code) -> Result<bool> {
        let conn = incoming.accept()?.await?;
        let (mut tx, mut rx) = conn.accept_bi().await?;
        let ask: LinkAsk = proto::receive(&mut rx, 1024).await?;
        let id = conn.remote_id();
        // The proof covers who is asking, so it can't be passed on for another laptop.
        let ok = m.check(&id, &ask.laptop, &ask.proof) && self.add(&id, &ask.laptop, c);
        let answer = if ok { LinkAnswer::Linked { host: *self.id().as_bytes(), drive: self.0.name.clone(), person: c.person.clone() } } else { LinkAnswer::No };
        proto::send(&mut tx, &answer).await?;
        tx.finish()?;
        let _ = timeout(Duration::from_secs(5), conn.closed()).await;
        Ok(ok)
    }

    fn add(&self, id: &EndpointId, laptop: &str, c: &Code) -> bool {
        let mut l = locked(&self.0.lists);
        // Checked under the lock, so one code can't let two in.
        if !l.codes.iter().any(|x| x.code == c.code) || c.until <= now_ms() {
            return false;
        }
        let laptop = names::plain_person(laptop);
        let from = c.lasting.then(|| c.code.clone());
        let old = l.linked.iter().position(|x| x.id == id.to_string() || (from.is_some() && x.code == from));
        let account = old.map(|i| l.linked.remove(i)).filter(|x| x.person == c.person).and_then(|x| x.account);
        if l.linked.len() >= MOST_LINKED {
            return false;
        }
        l.linked.push(Linked { id: id.to_string(), laptop: laptop.clone(), person: c.person.clone(), account, linked: now_ms(), seen: 0, code: from });
        if !c.lasting {
            l.codes.retain(|x| x.code != c.code);
        }
        self.save(&l);
        let left: Vec<String> = l.linked.iter().map(|x| x.id.clone()).collect();
        drop(l);
        self.close_unlinked(&left);
        self.note(Notice::Linked { laptop, person: c.person.clone() });
        true
    }

    pub fn unlink(&self, id: &str) {
        let mut l = locked(&self.0.lists);
        // A lasting code it came with would let it straight back in.
        let code = l.linked.iter().find(|x| x.id == id).and_then(|x| x.code.clone());
        l.linked.retain(|x| x.id != id);
        self.save(&l);
        let left: Vec<String> = l.linked.iter().map(|x| x.id.clone()).collect();
        drop(l);
        if let Some(c) = code {
            self.drop_code(&c);
        }
        self.close_unlinked(&left);
    }

    fn close_unlinked(&self, left: &[String]) {
        for v in locked(&self.0.visits).values().filter(|v| !left.contains(&v.laptop)) {
            v.conn.close(NOT_LINKED.into(), b"not linked");
        }
    }

    // Visits

    async fn accept(self, ep: Endpoint) {
        let slots = Arc::new(Semaphore::new(32));
        let mut n = 0u64;
        while let Some(incoming) = ep.accept().await {
            let Some(incoming) = proven(incoming) else { continue };
            let Ok(slot) = slots.clone().try_acquire_owned() else {
                incoming.refuse();
                continue;
            };
            n += 1;
            let me = self.clone();
            tokio::spawn(async move {
                let conn = async { anyhow::Ok(incoming.accept()?.await?) };
                let Ok(Ok(conn)) = timeout(Duration::from_secs(10), conn).await else { return };
                drop(slot);
                me.visit(n, conn).await;
            });
        }
    }

    async fn visit(&self, n: u64, conn: Connection) {
        let id = conn.remote_id().to_string();
        let who = {
            // Both locks together, so an unlink at this moment can't miss this visit.
            let l = locked(&self.0.lists);
            let Some(x) = l.linked.iter().find(|x| x.id == id) else {
                conn.close(NOT_LINKED.into(), b"not linked");
                return;
            };
            if self.paused() {
                conn.close(PAUSED.into(), b"paused");
                return;
            }
            let mut v = locked(&self.0.visits);
            // The newest visit of a laptop is the real one; older ones are leftovers.
            for old in v.values().filter(|v| v.laptop == id) {
                old.conn.close(0u32.into(), b"newer visit");
            }
            v.insert(n, Visit { laptop: id.clone(), person: x.person.clone(), conn: conn.clone(), good_until: None });
            Who { laptop: id, person: x.person.clone() }
        };
        let first = tokio::time::sleep(Duration::from_secs(30));
        tokio::pin!(first);
        let one_hello = Arc::new(tokio::sync::Mutex::new(()));
        loop {
            let s = tokio::select! {
                s = conn.accept_bi() => s,
                _ = &mut first, if !self.signed_in(n) => {
                    conn.close(0u32.into(), b"no sign-in");
                    break;
                }
            };
            let Ok((tx, rx)) = s else { break };
            let (me, who, hello) = (self.clone(), who.clone(), one_hello.clone());
            tokio::spawn(async move {
                if let Err(e) = me.serve(n, who, tx, rx, hello).await {
                    log::debug!("request: {e}");
                }
            });
        }
        let was = locked(&self.0.visits).remove(&n);
        if was.is_some_and(|v| v.good_until.is_some()) {
            self.tell_here();
        }
    }

    fn signed_in(&self, n: u64) -> bool {
        locked(&self.0.visits).get(&n).and_then(|v| v.good_until).is_some_and(|t| t > Instant::now())
    }

    fn people(&self) -> Vec<String> {
        let v = locked(&self.0.visits);
        let set: BTreeSet<String> = v.values().filter(|v| v.good_until.is_some()).map(|v| v.person.clone()).collect();
        set.into_iter().collect()
    }
    fn tell_here(&self) {
        let people = self.people();
        self.note(Notice::Here(people.clone()));
        let _ = self.0.events.send(Event::Here { people, plugged: self.store().is_ok() });
    }

    async fn hello(&self, n: u64, who: &Who, token: &str) -> Answer {
        let founder = match self.0.accounts.check(token).await {
            Ok(f) => f,
            Err(f) => return Answer::Fault(f),
        };
        {
            let mut l = locked(&self.0.lists);
            let Some(x) = l.linked.iter_mut().find(|x| x.id == who.laptop) else { return Answer::Fault(Fault::SignIn) };
            match &x.account {
                Some(a) if *a != founder.id => return Answer::Fault(Fault::WrongAccount),
                Some(_) => {}
                None => x.account = Some(founder.id.clone()),
            }
            x.seen = now_ms();
            self.save(&l);
        }
        let new = match locked(&self.0.visits).get_mut(&n) {
            Some(v) => v.good_until.replace(Instant::now() + Duration::from_secs(founder.good_for)).is_none(),
            None => return Answer::Fault(Fault::Off),
        };
        if new {
            self.tell_here();
        }
        Answer::Welcome { drive: self.0.name.clone(), person: who.person.clone() }
    }

    async fn serve(&self, n: u64, who: Who, mut tx: SendStream, mut rx: RecvStream, hello: Arc<tokio::sync::Mutex<()>>) -> Result<()> {
        let req: Request = timeout(Duration::from_secs(20), proto::receive(&mut rx, BIGGEST_REQUEST)).await??;
        if let Ask::Hello { token } = &req.ask {
            let _one = hello.lock().await;
            let a = self.hello(n, &who, token).await;
            proto::send(&mut tx, &a).await?;
            tx.finish()?;
            return Ok(());
        }
        if !self.signed_in(n) {
            proto::send(&mut tx, &Answer::Fault(Fault::SignIn)).await?;
            tx.finish()?;
            return Ok(());
        }
        if matches!(req.ask, Ask::Watch) {
            return self.tell(n, tx).await;
        }
        let mut data = Vec::new();
        if matches!(req.ask, Ask::Write { .. }) {
            timeout(Duration::from_secs(120), (&mut rx).take(PIECE as u64 + 1).read_to_end(&mut data)).await??;
        }
        let (answer, bytes) = if req.ask.changes() { (self.once(who, req).await, vec![]) } else { self.work(who, req.ask, data).await };
        proto::send(&mut tx, &answer).await?;
        tx.write_all(&bytes).await?;
        tx.finish()?;
        Ok(())
    }

    /// Changes run to the end even if the laptop drops out, and a repeat gets the first answer.
    async fn once(&self, who: Who, req: Request) -> Answer {
        let cell = {
            let mut r = locked(&self.0.replays);
            let key = (who.laptop.clone(), req.id);
            if let Some(c) = r.0.get(&key) {
                c.clone()
            } else {
                let c = Arc::new(OnceCell::new());
                r.0.insert(key.clone(), c.clone());
                r.1.push_back(key);
                if r.1.len() > REMEMBERED && let Some(old) = r.1.pop_front() {
                    r.0.remove(&old);
                }
                c
            }
        };
        let me = self.clone();
        tokio::spawn(async move { cell.get_or_init(|| async { me.work(who, req.ask, vec![]).await.0 }).await.clone() }).await.unwrap_or(Answer::Fault(Fault::Failed))
    }

    async fn work(&self, who: Who, ask: Ask, data: Vec<u8>) -> (Answer, Vec<u8>) {
        let store = match self.store() {
            Ok(s) => s,
            Err(f) => return (Answer::Fault(f), vec![]),
        };
        let r = tokio::task::spawn_blocking(move || work(&store, &who, ask, &data)).await;
        match r {
            Ok(Ok(a)) => a,
            Ok(Err(f)) => (Answer::Fault(f), vec![]),
            Err(_) => (Answer::Fault(Fault::Failed), vec![]),
        }
    }

    async fn tell(&self, n: u64, mut tx: SendStream) -> Result<()> {
        let mut hear = self.0.events.subscribe();
        proto::send(&mut tx, &Event::Here { people: self.people(), plugged: self.store().is_ok() }).await?;
        loop {
            let e = tokio::select! {
                e = hear.recv() => e,
                _ = tx.stopped() => return Ok(()),
            };
            let e = match e {
                Ok(e) => e,
                Err(broadcast::error::RecvError::Lagged(_)) => Event::Anything,
                Err(_) => return Ok(()),
            };
            if !self.signed_in(n) {
                return Ok(());
            }
            proto::send(&mut tx, &e).await?;
        }
    }
}

struct Shut(Endpoint);
impl Drop for Shut {
    fn drop(&mut self) {
        let ep = self.0.clone();
        tokio::spawn(async move { ep.close().await });
    }
}

/// Makes a visitor show it can receive at its address before any real work is done for it.
fn proven(i: Incoming) -> Option<Incoming> {
    if matches!(i.remote_addr(), IncomingAddr::Ip(_)) && !i.remote_addr_validated() {
        let _ = i.retry();
        return None;
    }
    Some(i)
}

fn folder_of(root: &Path, p: &Path) -> Option<String> {
    let inside = p.strip_prefix(root).ok()?;
    let parts: Option<Vec<&str>> = inside.parent()?.components().map(|c| c.as_os_str().to_str()).collect();
    Rel::parse(&parts?.join("/")).ok().map(|r| r.to_string())
}

fn work(s: &Store, who: &Who, ask: Ask, data: &[u8]) -> Result<(Answer, Vec<u8>), Fault> {
    let p = |s: &str| Rel::parse(s);
    let saved = |(at, entry, clash): (Rel, _, _)| Answer::Saved { path: at.to_string(), entry, clash };
    let a = match ask {
        Ask::List { path } => Answer::Entries(s.list(&p(&path)?)?),
        Ask::Stat { path } => Answer::Entry(s.stat(&p(&path)?)?),
        Ask::Read { path, version, offset, len } => return Ok((Answer::Data, s.read(&p(&path)?, &version, offset, len)?)),
        Ask::Begin { path, keep } => Answer::Stage(s.begin(who, &p(&path)?, keep)?),
        Ask::Write { stage, offset } => done(s.write(who, &stage, offset, data)?),
        Ask::Resize { stage, len } => done(s.resize(who, &stage, len)?),
        Ask::ReadStage { stage, offset, len } => return Ok((Answer::Data, s.read_stage(who, &stage, offset, len)?)),
        Ask::Commit { stage, path, base, changed } => saved(s.commit(who, &stage, &p(&path)?, base.as_deref(), changed)?),
        Ask::Abort { stage } => done(s.abort(who, &stage)?),
        Ask::SetTime { path, changed } => Answer::Entry(s.set_time(who, &p(&path)?, changed)?),
        Ask::MakeFolder { path } => Answer::Entry(s.make_folder(&p(&path)?)?),
        Ask::Move { from, to, replace, base } => saved(s.move_to(who, &p(&from)?, &p(&to)?, replace, base.as_deref())?),
        Ask::Delete { path, empty_only } => done(s.delete(who, &p(&path)?, empty_only)?),
        Ask::Trash => Answer::Trash(s.trash()?),
        Ask::PutBack { id } => {
            let at = s.put_back(&id)?;
            let entry = s.stat(&at)?;
            saved((at, entry, false))
        }
        Ask::Room => {
            let (total, free) = s.room()?;
            Answer::Room { total, free }
        }
        Ask::Projects => {
            let (drive, paths) = s.projects();
            Answer::Projects { drive, paths }
        }
        Ask::SetProject { path, on } => done(s.set_project(&p(&path)?, on)?),
        Ask::Hello { .. } | Ask::Watch => return Err(Fault::Failed),
    };
    Ok((a, vec![]))
}

fn done(_: ()) -> Answer {
    Answer::Done
}
