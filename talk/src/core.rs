//! Everything that happens passes through here, one thing at a time: what the desktop asks for, what the
//! other laptop says, and the clock.
use crate::{
    book::{self, Book, Card, Item, Note, Ref, What},
    link::{self, Meeting},
    media::{self, Choice, Happened, Line, Media, Shown},
    net::Net,
    wire::{self, Help, Input, Live, Msg, WantFile},
};
use anyhow::{Context, Result, bail, ensure};
use iroh::{
    Endpoint, EndpointId, SecretKey,
    endpoint::{Connection, ConnectionError},
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::Arc,
    time::{Duration, Instant},
};
use tokio::{
    io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt},
    sync::{
        mpsc::{UnboundedReceiver, UnboundedSender, unbounded_channel},
        oneshot, watch,
    },
    task::{AbortHandle, JoinSet, block_in_place},
    time::{sleep, timeout},
};

const RINGS: Duration = Duration::from_secs(45);
const LOST: Duration = Duration::from_secs(25);
const CODE_LASTS: Duration = Duration::from_secs(600);
const PICTURE: u64 = 25 << 20;

#[derive(Deserialize, Debug)]
#[serde(tag = "do", rename_all = "lowercase")]
pub enum Do {
    /// Show a code for the other laptop to type.
    Code,
    /// Type the code the other laptop shows.
    Link { code: String },
    Nolink,
    Unlink,
    Say {
        #[serde(default)]
        text: String,
        #[serde(default)]
        reply: String,
        #[serde(default)]
        files: Vec<PathBuf>,
        card: Option<Card>,
    },
    Edit { id: String, text: String },
    Drop { id: String },
    Mark { id: String, mark: String },
    Seen,
    Typing { on: bool },
    /// `keep`: into Downloads, for the person. Otherwise only to show it here.
    Fetch { id: String, n: usize, keep: bool },
    Nofetch { id: String, n: usize },
    Ring { #[serde(default)] video: bool, #[serde(default)] help: bool },
    Take { #[serde(default)] video: bool },
    End,
    Mic { on: bool },
    Camera { on: bool },
    Screen { node: u32, width: u32, height: u32, #[serde(default)] whole: bool },
    Noscreen,
    Sound { on: bool },
    Devices,
    Choose { mic: String, speaker: String, camera: String },
    Help { say: Help },
    Input { input: Input },
    #[cfg(feature = "pretend")]
    Told,
}

enum Ev {
    Up(Connection),
    Got(usize, Msg),
    Down(usize, bool),
    Linked(EndpointId, String),
    NoLink(&'static str),
    /// Which file of mine a request means.
    Which(u64, usize, oneshot::Sender<Option<PathBuf>>),
    Fetched(String, usize, bool, Result<PathBuf, String>),
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Stage {
    Calling,
    Ringing,
    Talking,
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Helping {
    No,
    /// I asked to use theirs, or asked them to use mine.
    Asked,
    Offered,
    /// They asked me the same.
    AskedMe,
    OfferedMe,
    /// I use their laptop. They use mine.
    Theirs,
    Mine,
}

struct Call {
    id: u64,
    stage: Stage,
    mine: bool,
    video: bool,
    help_first: bool,
    since: u64,
    begun: Instant,
    me: Live,
    whole: bool,
    them: Live,
    help: Helping,
    lost: Option<Instant>,
    poor: u8,
}

struct Up {
    conn: Connection,
    say: UnboundedSender<Msg>,
    at: Instant,
    ready: bool,
}

pub struct Setup {
    pub dir: PathBuf,
    pub run: PathBuf,
    pub downloads: PathBuf,
    pub name: String,
    pub net: Net,
}

pub struct Core {
    s: Setup,
    out: UnboundedSender<Value>,
    ev: UnboundedSender<Ev>,
    happened: media::Tell,
    ep: Endpoint,
    me: EndpointId,
    old: Vec<Book>,
    book: Option<Book>,
    them: watch::Sender<Option<EndpointId>>,
    is_up: watch::Sender<bool>,
    up: Option<Up>,
    line: Arc<Line>,
    media: Option<Media>,
    choice: Choice,
    call: Option<Call>,
    linking: Option<AbortHandle>,
    fetching: HashMap<(String, usize), AbortHandle>,
    modest: bool,
    linked: Option<Instant>,
}

fn key(dir: &Path) -> Result<SecretKey> {
    use std::os::unix::fs::OpenOptionsExt;
    let file = dir.join("key");
    if let Ok(b) = std::fs::read(&file) {
        return Ok(SecretKey::from_bytes(b.as_slice().try_into().context("the key file is damaged")?));
    }
    let k = SecretKey::from_bytes(&link::random());
    let mut f = std::fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(file)?;
    std::io::Write::write_all(&mut f, &k.to_bytes())?;
    f.sync_all()?;
    Ok(k)
}

pub async fn run(s: Setup, mut asks: UnboundedReceiver<Do>, out: UnboundedSender<Value>) -> Result<()> {
    std::fs::create_dir_all(&s.dir)?;
    std::fs::create_dir_all(&s.run)?;
    let ep = s.net.endpoint(key(&s.dir)?, wire::ALPN).await?;
    let (ev, mut evs) = unbounded_channel();
    let (happened, mut happens) = unbounded_channel();
    let mut old = Book::open_all(&s.dir)?;
    let book = match old.last() {
        Some(b) if !b.state.them.is_empty() => old.pop(),
        _ => None,
    };
    old.iter_mut().for_each(Book::retire);
    let them = watch::Sender::new(book.as_ref().and_then(|b| b.state.them.parse().ok()));
    let modest = std::thread::available_parallelism().map_or(1, |n| n.get()) <= 4;
    let mut c = Core {
        me: ep.id(), s, out, ev, happened, ep, old, book, them, is_up: watch::Sender::new(false), up: None, line: Arc::default(), media: None, choice: Choice::default(), call: None, linking: None,
        fetching: HashMap::new(), modest, linked: None,
    };
    tokio::spawn(answer(c.ep.clone(), c.them.subscribe(), c.ev.clone()));
    tokio::spawn(dial(c.ep.clone(), c.s.net.clone(), c.them.subscribe(), c.is_up.subscribe(), c.ev.clone()));
    c.tell_friend();
    c.tell_chat();
    let mut tick = tokio::time::interval(Duration::from_millis(500));
    tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
    loop {
        tokio::select! {
            a = asks.recv() => match a {
                Some(a) => if let Err(e) = c.ask(a) { c.oops(e) },
                None => break,   // the desktop is gone
            },
            Some(e) = evs.recv() => if let Err(e) = c.event(e) { c.oops(e) },
            Some(h) = happens.recv() => c.media_said(h),
            _ = tick.tick() => c.tick(),
        }
    }
    c.end("left");
    let _ = timeout(Duration::from_secs(2), async {
        sleep(Duration::from_millis(150)).await;
        c.ep.close().await
    }).await;
    Ok(())
}

// ---- The link ----

/// Takes connections, from the linked laptop only.
async fn answer(ep: Endpoint, them: watch::Receiver<Option<EndpointId>>, ev: UnboundedSender<Ev>) {
    while let Some(i) = ep.accept().await {
        let (them, ev) = (them.clone(), ev.clone());
        tokio::spawn(async move {
            let Ok(Ok(conn)) = timeout(Duration::from_secs(10), async { i.accept().map_err(anyhow::Error::from)?.await.map_err(anyhow::Error::from) }).await else { return };
            if Some(conn.remote_id()) == *them.borrow() {
                let _ = ev.send(Ev::Up(conn));
            } else {
                conn.close(wire::NOT_LINKED.into(), b"not linked");
            }
        });
    }
}

async fn dial(ep: Endpoint, net: Net, mut them: watch::Receiver<Option<EndpointId>>, mut up: watch::Receiver<bool>, ev: UnboundedSender<Ev>) {
    let mut wait = 2;
    loop {
        let Some(id) = *them.borrow_and_update() else {
            if them.changed().await.is_err() { return }
            wait = 2;
            continue;
        };
        if up.wait_for(|u| !u).await.is_err() { return }
        match timeout(Duration::from_secs(20), ep.connect(net.find(id), wire::ALPN)).await {
            Ok(Ok(conn)) if conn.remote_id() == id => {
                let _ = ev.send(Ev::Up(conn));
                wait = 2;
            }
            Ok(Err(e)) => log::debug!("not there: {e}"),
            _ => {}
        }
        tokio::select! {
            _ = sleep(Duration::from_secs(wait)) => {}
            r = them.changed() => if r.is_err() { return },
        }
        wait = (wait * 2).min(30);
    }
}

/// Everything that comes in over one connection.
async fn listen(conn: Connection, line: Arc<Line>, ev: UnboundedSender<Ev>) {
    let id = conn.stable_id();
    let words = async {
        let mut s = conn.accept_uni().await?;
        loop {
            let m: Msg = wire::get(&mut s).await?;
            ev.send(Ev::Got(id, m))?;
        }
        #[allow(unreachable_code)]
        anyhow::Ok(())
    };
    let pieces = async {
        let mut soon = tokio::time::interval(Duration::from_millis(10));
        soon.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
        loop {
            tokio::select! {
                b = conn.read_datagram() => match b {
                    Ok(b) => line.arrived(b),
                    Err(_) => return,
                },
                _ = soon.tick(), if line.busy() => line.chase(),
            }
        }
    };
    let files = async {
        while let Ok((mut to, mut from)) = conn.accept_bi().await {
            let ev = ev.clone();
            tokio::spawn(async move {
                let give = async {
                    let w: WantFile = timeout(Duration::from_secs(10), wire::get(&mut from)).await??;
                    let (tx, rx) = oneshot::channel();
                    ev.send(Ev::Which(w.seq, w.n, tx))?;
                    let path = rx.await?.context("no such file")?;
                    let mut f = tokio::fs::File::open(path).await?;
                    let about = f.metadata().await?;
                    ensure!(about.is_file() && w.from <= about.len(), "not a file");
                    f.seek(std::io::SeekFrom::Start(w.from)).await?;
                    to.write_all(&about.len().to_be_bytes()).await?;
                    let mut b = vec![0; 256 << 10];
                    loop {
                        let n = f.read(&mut b).await?;
                        if n == 0 { break }
                        to.write_all(&b[..n]).await?;
                    }
                    to.finish()?;
                    let _ = to.stopped().await;
                    anyhow::Ok(())
                };
                if let Err(e) = give.await {
                    log::info!("a file wasn't sent: {e:#}");
                    let _ = to.reset(1u32.into());
                }
            });
        }
    };
    tokio::select! {
        r = words => if let Err(e) = r {
            log::info!("the other laptop: {e:#}");
            if conn.close_reason().is_none() { conn.close(2u32.into(), b"unclear") }
        },
        _ = pieces => {}
        _ = files => {}
    }
    let removed = matches!(conn.closed().await, ConnectionError::ApplicationClosed(c) if c.error_code == wire::NOT_LINKED.into());
    let _ = ev.send(Ev::Down(id, removed));
}

async fn fetch(conn: Connection, w: WantFile, size: u64, part: PathBuf, to: PathBuf, told: impl Fn(u64)) -> Result<PathBuf> {
    let (mut ask, mut from) = conn.open_bi().await?;
    wire::put(&mut ask, &w).await?;
    ask.finish()?;
    let mut n = [0; 8];
    if from.read_exact(&mut n).await.is_err() {
        bail!("It isn’t on the other laptop anymore.");
    }
    ensure!(u64::from_be_bytes(n) == size, "It was changed after it was sent. Ask for it again.");
    let mut f = tokio::fs::OpenOptions::new().create(true).write(true).truncate(false).open(&part).await?;
    f.set_len(w.from).await?;
    f.seek(std::io::SeekFrom::Start(w.from)).await?;
    let (mut have, mut last) = (w.from, Instant::now());
    let mut b = vec![0; 256 << 10];
    while let Some(n) = from.read(&mut b).await.context("The connection stopped. Press Download to carry on.")? {
        have += n as u64;
        ensure!(have <= size, "It was changed after it was sent. Ask for it again.");
        f.write_all(&b[..n]).await.context("There isn’t enough room on this laptop.")?;
        if last.elapsed() > Duration::from_millis(250) {
            last = Instant::now();
            told(have);
        }
    }
    f.sync_all().await?;
    ensure!(have == size, "The connection stopped. Press Download to carry on.");
    let to = free(&to);
    if tokio::fs::rename(&part, &to).await.is_err() {
        tokio::fs::copy(&part, &to).await.context("There isn’t enough room on this laptop.")?;
        let _ = tokio::fs::remove_file(&part).await;
    }
    Ok(to)
}

/// The same name with a number behind it when it is taken.
fn free(p: &Path) -> PathBuf {
    let (stem, end) = (p.file_stem().unwrap_or_default().to_string_lossy(), p.extension().map(|e| format!(".{}", e.to_string_lossy())).unwrap_or_default());
    (1..).map(|n| if n == 1 { p.to_path_buf() } else { p.with_file_name(format!("{stem} ({n}){end}")) }).find(|p| !p.exists()).unwrap()
}

fn is_picture(f: &Note) -> bool {
    let n = f.name.to_lowercase();
    f.size <= PICTURE && [".png", ".jpg", ".jpeg", ".webp"].iter().any(|e| n.ends_with(e))
}

/// This laptop shows the code and waits. Several can knock at once, so that one that went quiet on the way holds nobody
/// up. Only a wrong proof counts as a try: a connection that never came through says nothing about the code.
async fn show_code(net: Net, m: Meeting, me: EndpointId, name: String) -> Result<(EndpointId, String)> {
    let ep = net.endpoint(m.key.clone(), wire::LINK_ALPN).await?;
    let m = Arc::new(m);
    let (mut tries, mut knocks) = (0, JoinSet::new());
    loop {
        tokio::select! {
            i = ep.accept(), if knocks.len() < 8 => {
                let Some(i) = i else { bail!("closed") };
                let (m, name) = (m.clone(), name.clone());
                knocks.spawn(async move {
                    let hello = timeout(Duration::from_secs(15), async {
                        let conn = i.accept()?.await?;
                        let (to, mut from) = conn.accept_bi().await?;
                        let (their_name, proof): (String, Vec<u8>) = wire::get(&mut from).await?;
                        anyhow::Ok((conn, to, their_name, proof))
                    }).await;
                    let (conn, mut to, their_name, proof) = match hello {
                        Ok(Ok(h)) => h,
                        r => {
                            log::info!("someone knocked and went away: {:?}", r.map(|r| r.map(|_| ())));
                            return None;
                        }
                    };
                    let them = conn.remote_id();
                    if !m.check("types", &m.key.public(), &them, &their_name, &proof) {
                        return Some(Err(()));
                    }
                    let answer = async {
                        wire::put(&mut to, &(me, name.clone(), m.prove("shows", &me, &them, &name).to_vec())).await?;
                        to.finish()?;
                        anyhow::Ok(())
                    };
                    matches!(timeout(Duration::from_secs(5), answer).await, Ok(Ok(()))).then_some(Ok((conn, their_name)))
                });
            }
            Some(turn) = knocks.join_next() => match turn {
                Ok(Some(Ok((conn, name)))) => {
                    let them = conn.remote_id();
                    // This laptop is ready for them at once; the answer finds its way meanwhile.
                    tokio::spawn(async move {
                        let _ = timeout(Duration::from_secs(5), conn.closed()).await;
                        ep.close().await;
                    });
                    return Ok((them, name));
                }
                Ok(Some(Err(()))) => {
                    tries += 1;
                    ensure!(tries < 5, "too many tries");
                }
                _ => {}
            },
        }
    }
}

/// This laptop types it.
async fn type_code(ep: Endpoint, net: Net, m: Meeting, name: String) -> Result<(EndpointId, String)> {
    let me = ep.id();
    // The laptop that shows the code needs a moment to be found.
    let conn = loop {
        match timeout(Duration::from_secs(12), ep.connect(net.find(m.key.public()), wire::LINK_ALPN)).await {
            Ok(Ok(c)) => break c,
            r => log::info!("not there yet: {:?}", r.map(|r| r.map(|_| ()))),
        }
        sleep(Duration::from_millis(700)).await;
    };
    let (mut to, mut from) = conn.open_bi().await?;
    wire::put(&mut to, &(name.clone(), m.prove("types", &m.key.public(), &me, &name).to_vec())).await?;
    to.finish()?;
    let (them, their_name, proof): (EndpointId, String, Vec<u8>) = wire::get(&mut from).await?;
    ensure!(m.check("shows", &them, &me, &their_name, &proof), "wrong proof");
    conn.close(0u32.into(), b"done");
    Ok((them, their_name))
}

impl Core {
    fn tell(&self, v: Value) {
        let _ = self.out.send(v);
    }
    fn oops(&self, e: anyhow::Error) {
        log::warn!("{e:#}");
        self.tell(json!({"oops": e.to_string()}));
    }
    fn say(&self, m: Msg) {
        if let Some(u) = &self.up {
            let _ = u.say.send(m);
        }
    }
    fn ready(&self) -> bool {
        self.up.as_ref().is_some_and(|u| u.ready)
    }

    // ---- Telling the desktop ----
    fn tell_friend(&self) {
        let direct = self.up.as_ref().is_some_and(|u| u.conn.paths().iter().any(|p| p.is_selected() && p.is_ip()));
        self.tell(json!({"friend": self.book.as_ref().map(|b| json!({"name": b.state.name, "on": self.ready(), "direct": direct}))}));
    }
    fn tell_chat(&self) {
        let items: Vec<Item> = self.old.iter().chain(&self.book).flat_map(Book::items).collect();
        self.tell(json!({"chat": items}));
        for b in self.book.iter() {
            for (k, p) in &b.state.theirs {
                let Some((seq, n)) = k.split_once('/') else { continue };
                self.tell(json!({"file": {"id": format!("{}t{seq}", b.part()), "n": n.parse::<usize>().unwrap_or(0), "path": p, "state": if p.exists() { "here" } else { "gone" }}}));
            }
            for (k, p) in &b.state.mine {
                let Some((seq, n)) = k.split_once('/') else { continue };
                self.tell(json!({"file": {"id": format!("{}m{seq}", b.part()), "n": n.parse::<usize>().unwrap_or(0), "path": p, "state": if p.exists() { "here" } else { "gone" }}}));
            }
        }
        self.tell_marks();
    }
    fn tell_marks(&self) {
        let b = self.book.as_ref();
        self.tell(json!({"marks": {"have": b.map_or(0, |b| b.state.have), "read": b.map_or(0, |b| b.state.read), "unread": b.map_or(0, |b| b.unread())}}));
    }
    fn tell_item(&self, i: Option<Item>, fresh: bool) {
        if let Some(i) = i {
            self.tell(json!({"item": i, "fresh": fresh}));
        }
    }
    fn tell_call(&self) {
        let v = self.call.as_ref().map(|c| {
            json!({
                "id": c.id.to_string(), "stage": match c.stage { Stage::Calling => "calling", Stage::Ringing => "ringing", Stage::Talking => "talking" }, "mine": c.mine, "video": c.video, "asksHelp": c.help_first, "since": c.since,
                "me": c.me, "them": c.them, "lost": c.lost.is_some(), "poor": c.poor >= 4,
                "help": match c.help { Helping::No => "", Helping::Asked => "asked", Helping::Offered => "offered", Helping::AskedMe => "askedme", Helping::OfferedMe => "offeredme", Helping::Theirs => "theirs", Helping::Mine => "mine" },
            })
        });
        self.tell(json!({"call": v}));
    }

    // ---- What the desktop asks ----
    fn mine(&self, id: &str) -> Result<(bool, u64)> {
        let b = self.book.as_ref().context("Connect the other laptop first.")?;
        let rest = id.strip_prefix(&b.part().to_string()).context("That message is from before.")?;
        ensure!(b.item(id).is_some(), "That message isn’t here.");
        Ok((rest.starts_with('m'), rest[1..].parse()?))
    }
    fn write(&mut self, what: What) -> Result<u64> {
        let b = self.book.as_mut().context("Connect the other laptop first.")?;
        let (line, item) = b.write(what)?;
        let seq = line.seq;
        if self.ready() {
            self.say(Msg::Line { line });
        }
        self.tell_item(item, true);
        Ok(seq)
    }

    fn ask(&mut self, a: Do) -> Result<()> {
        match a {
            Do::Code => {
                self.stop_link();
                let code = link::fresh_code();
                self.tell(json!({"code": link::pretty(&code), "until": book::now() + CODE_LASTS.as_millis() as u64}));
                let (net, me, name, ev) = (self.s.net.clone(), self.me, self.s.name.clone(), self.ev.clone());
                self.linking = Some(tokio::spawn(async move {
                    let work = async {
                        let m = tokio::task::spawn_blocking(move || link::meeting(&code)).await??;
                        show_code(net, m, me, name).await
                    };
                    let _ = ev.send(match timeout(CODE_LASTS, work).await {
                        Ok(Ok((id, name))) => Ev::Linked(id, name),
                        Ok(Err(e)) => {
                            log::warn!("linking: {e:#}");
                            Ev::NoLink("That didn’t work. Make a new code.")
                        }
                        Err(_) => Ev::NoLink("The code ran out. Make a new one."),
                    });
                }).abort_handle());
            }
            Do::Link { code } => {
                self.stop_link();
                if link::read_code(&code).is_none() {
                    return self.event(Ev::NoLink("A code has 16 letters and numbers. Check it on the other laptop."));
                }
                self.tell(json!({"linking": true}));
                let (ep, net, name, ev) = (self.ep.clone(), self.s.net.clone(), self.s.name.clone(), self.ev.clone());
                self.linking = Some(tokio::spawn(async move {
                    let work = async {
                        let m = tokio::task::spawn_blocking(move || link::meeting(&code)).await??;
                        type_code(ep, net, m, name).await
                    };
                    let _ = ev.send(match timeout(Duration::from_secs(60), work).await {
                        Ok(Ok((id, name))) => Ev::Linked(id, name),
                        r => {
                            log::warn!("linking: {r:?}");
                            Ev::NoLink("No laptop is waiting with that code. Check the code, and that both are on the internet.")
                        }
                    });
                }).abort_handle());
            }
            Do::Nolink => {
                self.stop_link();
                self.tell(json!({"linking": false}));
            }
            Do::Unlink => self.unlink(),
            Do::Say { text, reply, files, card } => self.send(text.trim().to_string(), reply, files, card)?,
            Do::Edit { id, text } => {
                let (mine, to) = self.mine(&id)?;
                ensure!(mine, "Only your own messages can be changed.");
                let text = text.trim().to_string();
                ensure!(!text.is_empty(), "Write something, or delete the message.");
                self.write(What::Edit { to, text })?;
            }
            Do::Drop { id } => {
                let (mine, to) = self.mine(&id)?;
                ensure!(mine, "Only your own messages can be deleted.");
                self.write(What::Drop { to })?;
            }
            Do::Mark { id, mark } => {
                let (own, seq) = self.mine(&id)?;
                self.write(What::Mark { to: Ref { own, seq }, mark })?;
            }
            Do::Seen => {
                if let Some(b) = &mut self.book
                    && b.state.seen < b.copied()
                {
                    b.state.seen = b.copied();
                    b.save()?;
                    let seq = b.state.seen;
                    self.say(Msg::Seen { seq });
                    self.tell_marks();
                }
            }
            Do::Typing { on } => self.say(Msg::Typing { on }),
            Do::Fetch { id, n, keep } => self.fetch(&id, n, keep)?,
            Do::Nofetch { id, n } => {
                if let Some(t) = self.fetching.remove(&(id.clone(), n)) {
                    t.abort();
                }
                self.tell(json!({"file": {"id": id, "n": n, "state": ""}}));
            }
            Do::Ring { video, help } => self.ring(video, help)?,
            Do::Take { video } => {
                let Some(c) = self.call.as_mut().filter(|c| c.stage == Stage::Ringing) else { return Ok(()) };
                c.me.camera = video;
                let call = c.id;
                self.say(Msg::Take { call });
                self.talk();
            }
            Do::End => self.end("ended"),
            Do::Mic { on } => {
                if let Some(c) = &mut self.call {
                    c.me.mic = on;
                }
                if let Some(m) = &mut self.media {
                    m.mute(!on);
                }
                self.live();
            }
            Do::Camera { on } => self.camera(on),
            Do::Screen { node, width, height, whole } => self.screen(Some(Shown { node, width, height }), whole),
            Do::Noscreen => self.screen(None, false),
            Do::Sound { on } => {
                if let Some(m) = &mut self.media
                    && self.call.as_ref().is_some_and(|c| c.me.screen || !on)
                {
                    match block_in_place(|| m.sound(on)) {
                        Ok(()) => self.call.as_mut().unwrap().me.sound = on,
                        Err(e) => self.oops(e.context("The computer’s sound can’t be shared right now.")),
                    }
                    self.live();
                }
            }
            Do::Devices => {
                let out = self.out.clone();
                tokio::task::spawn_blocking(move || {
                    if gst::init().is_ok() {
                        let (mics, speakers) = media::sounds();
                        let _ = out.send(json!({"devices": {"cameras": media::cameras(), "mics": mics, "speakers": speakers}}));
                    }
                });
            }
            Do::Choose { mic, speaker, camera } => {
                self.choice = Choice { mic, speaker, camera };
                if let Some(m) = &mut self.media {
                    let c = self.choice.clone();
                    block_in_place(|| m.choose(c));
                }
            }
            Do::Help { say } => self.help(say),
            Do::Input { input } => {
                if let Some(c) = &self.call
                    && c.help == Helping::Theirs
                    && input.fine()
                {
                    self.say(Msg::Input { call: c.id, input });
                }
            }
            #[cfg(feature = "pretend")]
            Do::Told => self.tell(json!({"told": self.media.as_ref().map(Media::told)})),
        }
        Ok(())
    }

    fn stop_link(&mut self) {
        if let Some(l) = self.linking.take() {
            l.abort();
        }
    }
    fn unlink(&mut self) {
        self.end("ended");
        if let Some(u) = self.up.take() {
            u.conn.close(wire::NOT_LINKED.into(), b"not linked");
        }
        self.line.set_conn(None);
        self.is_up.send_replace(false);
        self.fetching.drain().for_each(|(_, t)| t.abort());
        if let Some(mut b) = self.book.take() {
            b.state.them.clear();
            if let Err(e) = b.save() {
                self.oops(e);
            }
            b.retire();
            self.old.push(b);
        }
        self.them.send_replace(None);
        self.tell_friend();
        self.tell_chat();
    }

    fn send(&mut self, text: String, reply: String, files: Vec<PathBuf>, card: Option<Card>) -> Result<()> {
        ensure!(!text.is_empty() || !files.is_empty() || card.is_some(), "Write something first.");
        ensure!(text.chars().count() <= book::MOST_TEXT, "That message is too long. Send it as a file.");
        ensure!(files.len() <= 20, "Up to 20 files fit in one message.");
        let reply = if reply.is_empty() { None } else { self.mine(&reply).ok().map(|(own, seq)| Ref { own, seq }) };
        let mut notes = vec![];
        for f in &files {
            let about = std::fs::metadata(f).with_context(|| format!("{} can’t be opened.", f.display()))?;
            ensure!(!about.is_dir(), "Folders can’t be sent yet. Make a ZIP of it in Files first.");
            ensure!(about.is_file(), "That isn’t a file.");
            notes.push(Note { name: book::plain_name(&f.file_name().unwrap_or_default().to_string_lossy()), size: about.len() });
        }
        ensure!(self.book.is_some(), "Connect the other laptop first.");
        let b = self.book.as_mut().unwrap();
        // The paths come first: the other laptop may ask the moment it reads the message.
        let seq = b.written() + 1;
        for (n, f) in files.iter().enumerate() {
            b.state.mine.insert(format!("{seq}/{n}"), std::fs::canonicalize(f)?);
        }
        if !files.is_empty() {
            b.save()?;
        }
        let part = b.part();
        self.write(What::Say { text, reply, files: notes, card })?;
        for (n, f) in files.iter().enumerate() {
            self.tell(json!({"file": {"id": format!("{part}m{seq}"), "n": n, "path": f, "state": "here"}}));
        }
        Ok(())
    }

    fn fetch(&mut self, id: &str, n: usize, keep: bool) -> Result<()> {
        let (mine, seq) = self.mine(id)?;
        let b = self.book.as_ref().unwrap();
        let note = b.item(id).and_then(|i| i.files.get(n)).context("That file isn’t here.")?.clone();
        let spot = (id.to_string(), n);
        let known = if mine { &b.state.mine } else { &b.state.theirs }.get(&format!("{seq}/{n}")).filter(|p| p.exists()).cloned();
        if mine || self.fetching.contains_key(&spot) {
            return Ok(());
        }
        std::fs::create_dir_all(&self.s.downloads)?;
        let kept = self.s.downloads.join(&note.name);
        // Shown here already: a copy is all it takes.
        if let Some(p) = known {
            if keep && p.starts_with(b.folder()) {
                let to = free(&kept);
                std::fs::copy(&p, &to).context("There isn’t enough room on this laptop.")?;
                self.tell(json!({"file": {"id": id, "n": n, "path": to, "state": "here", "kept": true}}));
            }
            return Ok(());
        }
        let Some(u) = self.up.as_ref().filter(|u| u.ready) else { bail!("{} has to be online to send this file.", b.state.name) };
        let shown = b.folder().join("pictures");
        std::fs::create_dir_all(&shown)?;
        let to = if keep { kept } else { shown.join(format!("{seq}-{n}{}", Path::new(&note.name).extension().map(|e| format!(".{}", e.to_string_lossy())).unwrap_or_default())) };
        let part = b.folder().join(format!("{seq}-{n}.part"));
        let from = std::fs::metadata(&part).map_or(0, |m| m.len()).min(note.size);
        let (out, ev, conn, id_) = (self.out.clone(), self.ev.clone(), u.conn.clone(), id.to_string());
        let task = tokio::spawn(async move {
            let told = |have: u64| drop(out.send(json!({"file": {"id": id_, "n": n, "state": "coming", "got": have, "quiet": !keep}})));
            told(from);
            let r = fetch(conn, WantFile { seq, n, from }, note.size, part, to, told).await;
            let _ = ev.send(Ev::Fetched(id_, n, keep, r.map_err(|e| e.to_string())));
        });
        self.fetching.insert(spot, task.abort_handle());
        Ok(())
    }
    /// Pictures come by themselves, so they show in the conversation.
    fn fetch_pictures(&mut self) {
        let Some(b) = self.book.as_ref().filter(|_| self.ready()) else { return };
        let want: Vec<(String, usize)> = b.items().iter().rev().filter(|i| !i.mine)
            .flat_map(|i| i.files.iter().enumerate().filter(|(n, f)| is_picture(f) && !b.state.theirs.contains_key(&format!("{}/{n}", i.seq))).map(|(n, _)| (i.id.clone(), n))).take(3).collect();
        for (id, n) in want {
            let _ = self.fetch(&id, n, false);
        }
    }

    // ---- Calls ----
    fn ring(&mut self, video: bool, help: bool) -> Result<()> {
        if self.call.is_some() {
            return Ok(());
        }
        let name = self.book.as_ref().context("Connect the other laptop first.")?.state.name.clone();
        ensure!(self.ready(), "{name} isn’t online right now.");
        let id = u64::from_be_bytes(link::random()) >> 12 | 1; // fits a number in JSON
        self.call = Some(Call::new(id, Stage::Calling, true, video, help));
        self.say(Msg::Ring { call: id, video, help });
        self.tell_call();
        Ok(())
    }

    fn talk(&mut self) {
        let Some(c) = &mut self.call else { return };
        c.stage = Stage::Talking;
        c.since = book::now();
        c.begun = Instant::now();
        self.line.set_call(c.id);
        let camera = c.me.camera;
        c.me = Live { mic: true, ..Live::default() };
        match Media::new(self.line.clone(), self.happened.clone(), self.s.run.clone(), self.choice.clone(), self.modest) {
            Ok(mut m) => {
                block_in_place(|| m.talk());
                self.media = Some(m);
            }
            Err(e) => self.oops(e.context("Sound and picture don’t work on this laptop.")),
        }
        self.live();
        if camera {
            self.camera(true);
        }
    }

    fn live(&self) {
        if let Some(c) = &self.call
            && c.stage == Stage::Talking
        {
            self.say(Msg::Live { call: c.id, live: c.me });
        }
        self.tell_call();
    }
    fn camera(&mut self, on: bool) {
        let Some(c) = &mut self.call else { return };
        if let Some(m) = &mut self.media {
            let r = block_in_place(|| m.camera(on));
            c.me.camera = on && r.is_ok();
            if let Err(e) = r {
                log::warn!("camera: {e:#}");
                self.tell(json!({"oops": "The camera can’t be used right now. Another app may be using it."}));
            }
        } else {
            c.me.camera = on;
        }
        self.live();
    }
    fn screen(&mut self, what: Option<Shown>, whole: bool) {
        let (Some(c), Some(m)) = (&mut self.call, &mut self.media) else { return };
        let on = what.is_some();
        let r = block_in_place(|| m.screen(what));
        c.me.screen = on && r.is_ok();
        c.whole = c.me.screen && whole;
        if !c.me.screen {
            m.stop(true, media::SOUND);
            c.me.sound = false;
        }
        // Nobody uses a laptop they can't see.
        let blind = c.help == Helping::Mine && !c.whole;
        if let Err(e) = r {
            self.oops(e.context("The screen can’t be shared right now."));
        }
        if blind {
            self.help(Help::Stop);
        }
        self.live();
    }

    fn end(&mut self, why: &str) {
        let Some(c) = self.call.take() else { return };
        self.media = None;
        self.say(Msg::End { call: c.id, why: why.into() });
        self.over(&c, why);
    }
    fn over(&mut self, c: &Call, why: &str) {
        self.media = None;
        self.tell(json!({"call": null, "over": why, "mine": c.mine, "stage": if c.stage == Stage::Talking { "talking" } else { "ringing" }}));
        if c.mine && self.book.is_some() {
            let (how, secs) = match c.stage {
                Stage::Talking => ("talked", c.begun.elapsed().as_secs()),
                _ if why == "declined" => ("declined", 0),
                _ => ("missed", 0),
            };
            if let Err(e) = self.write(What::Call { how: how.into(), secs, video: c.video }) {
                self.oops(e);
            }
        }
    }

    // ---- Helping ----
    fn help(&mut self, say: Help) {
        let Some(c) = self.call.as_mut().filter(|c| c.stage == Stage::Talking) else { return };
        let next = match (say, c.help) {
            (Help::Ask, Helping::No) => Helping::Asked,
            (Help::Offer, Helping::No) => Helping::Offered,
            // Letting someone in takes a whole screen being shared; the desktop does that first.
            (Help::Yes, Helping::AskedMe) if c.whole => Helping::Mine,
            (Help::Yes, Helping::OfferedMe) => Helping::Theirs,
            (Help::No | Help::Stop, h) if h != Helping::No => Helping::No,
            _ => return,
        };
        c.help = next;
        let call = c.id;
        self.say(Msg::Help { call, say });
        self.tell_call();
    }
    fn they_help(&mut self, say: Help) {
        let Some(c) = &mut self.call else { return };
        let next = match (say, c.help) {
            (Help::Ask, Helping::No) => Helping::AskedMe,
            // Both pressed at once: the asking one goes first.
            (Help::Offer, Helping::No) => Helping::OfferedMe,
            (Help::Yes, Helping::Asked) => Helping::Theirs,
            // I offered, so my yes is already there. It counts only while my whole screen is shared.
            (Help::Yes, Helping::Offered) if c.whole => Helping::Mine,
            (Help::No | Help::Stop, h) if h != Helping::No => {
                self.tell(json!({"helpover": if say == Help::No { "no" } else { "stop" }}));
                Helping::No
            }
            _ => return,
        };
        self.call.as_mut().unwrap().help = next;
        self.tell_call();
    }

    // ---- What happens ----
    fn event(&mut self, e: Ev) -> Result<()> {
        match e {
            Ev::Up(conn) => self.came_up(conn),
            Ev::Got(id, m) => {
                if self.up.as_ref().is_some_and(|u| u.conn.stable_id() == id)
                    && let Err(e) = self.heard(m)
                {
                    log::warn!("the other laptop said something unclear: {e:#}");
                    self.up.as_ref().unwrap().conn.close(2u32.into(), b"unclear");
                }
            }
            Ev::Down(id, removed) => {
                // Right after linking the other laptop may need a moment to know this one, so that "no" doesn't count.
                let mut known = self.linked.is_none_or(|t| t.elapsed() > Duration::from_secs(60)) && self.up.is_none();
                if let Some(u) = self.up.as_ref().filter(|u| u.conn.stable_id() == id) {
                    known |= u.ready;
                    self.up = None;
                    self.line.set_conn(None);
                    self.is_up.send_replace(false);
                    match self.call.as_mut() {
                        Some(c) if c.stage == Stage::Talking && !removed => {
                            c.lost = Some(Instant::now());
                            // Control never survives a lost connection.
                            c.help = Helping::No;
                            self.tell_call();
                        }
                        Some(_) => self.end("lost"),
                        None => {}
                    }
                    self.tell_friend();
                }
                if removed && known && self.book.is_some() {
                    let name = self.book.as_ref().unwrap().state.name.clone();
                    self.unlink();
                    self.tell(json!({"removed": name}));
                }
            }
            Ev::Linked(id, name) => {
                self.linking = None;
                self.unlink();
                let part = self.old.last().map_or(1, |b| b.part() + 1);
                let mut b = Book::open(&self.s.dir, part)?;
                b.state.them = id.to_string();
                b.state.name = tidy(&name);
                b.save()?;
                self.tell(json!({"linked": b.state.name}));
                self.book = Some(b);
                self.linked = Some(Instant::now());
                self.them.send_replace(Some(id));
                self.tell_friend();
            }
            Ev::NoLink(why) => {
                self.linking = None;
                self.tell(json!({"linking": false, "why": why}));
            }
            Ev::Which(seq, n, back) => {
                let _ = back.send(self.book.as_ref().and_then(|b| b.state.mine.get(&format!("{seq}/{n}")).cloned()));
            }
            Ev::Fetched(id, n, keep, r) => {
                self.fetching.remove(&(id.clone(), n));
                let Ok((_, seq)) = self.mine(&id) else { return Ok(()) };
                match r {
                    Ok(p) => {
                        let b = self.book.as_mut().unwrap();
                        b.state.theirs.insert(format!("{seq}/{n}"), p.clone());
                        b.save()?;
                        self.tell(json!({"file": {"id": id, "n": n, "path": p, "state": "here", "kept": keep}}));
                        if !keep {
                            self.fetch_pictures();
                        }
                    }
                    Err(why) => self.tell(json!({"file": {"id": id, "n": n, "state": "failed", "why": why, "quiet": !keep}})),
                }
            }
        }
        Ok(())
    }

    fn came_up(&mut self, conn: Connection) {
        if self.book.as_ref().is_none_or(|b| b.state.them != conn.remote_id().to_string()) {
            conn.close(wire::NOT_LINKED.into(), b"not linked");
            return;
        }
        if let Some(u) = &self.up {
            // Both dialed at once: both ends keep the one the laptop with the smaller name made.
            let i_dialed = conn.side() == iroh::endpoint::Side::Client;
            if u.at.elapsed() < Duration::from_secs(4) && i_dialed != (self.me < conn.remote_id()) {
                conn.close(wire::REPLACED.into(), b"twice");
                return;
            }
            u.conn.close(wire::REPLACED.into(), b"twice");
        }
        let (say, mut said) = unbounded_channel::<Msg>();
        let to = conn.clone();
        tokio::spawn(async move {
            let r = async {
                let mut s = to.open_uni().await?;
                while let Some(m) = said.recv().await {
                    wire::put(&mut s, &m).await?;
                }
                anyhow::Ok(())
            };
            if let Err(e) = r.await {
                log::info!("sending: {e:#}");
            }
        });
        tokio::spawn(listen(conn.clone(), self.line.clone(), self.ev.clone()));
        self.line.set_conn(Some(conn.clone()));
        self.up = Some(Up { conn, say, at: Instant::now(), ready: false });
        self.is_up.send_replace(true);
        let b = self.book.as_ref().unwrap();
        let talking = self.call.as_ref().filter(|c| c.stage == Stage::Talking).map_or(0, |c| c.id);
        self.say(Msg::Hello { name: self.s.name.clone(), have: b.copied(), seen: b.state.seen, call: talking });
    }

    fn heard(&mut self, m: Msg) -> Result<()> {
        ensure!(self.ready() || matches!(m, Msg::Hello { .. }), "no hello first");
        let here = |c: &Option<Call>, id: u64| c.as_ref().is_some_and(|c| c.id == id);
        match m {
            Msg::Hello { name, have, seen, call } => {
                self.up.as_mut().unwrap().ready = true;
                let b = self.book.as_mut().unwrap();
                let name = tidy(&name);
                let behind = have > b.written();   // an older copy of this laptop: its next lines would look old to them
                (b.state.name, b.state.have, b.state.read) = (name, have.min(b.written()), seen.min(b.written()));
                b.save()?;
                for line in b.after(have).to_vec() {
                    self.say(Msg::Line { line });
                }
                if behind {
                    self.tell(json!({"oops": "This laptop has an older copy of the conversation. Connect the two laptops again to go on."}));
                }
                if let Some(c) = &mut self.call
                    && c.stage == Stage::Talking
                {
                    if c.id == call {
                        c.lost = None;
                        self.live();
                    } else {
                        let c = self.call.take().unwrap();
                        self.over(&c, "lost");
                    }
                }
                self.tell_friend();
                self.tell_marks();
                self.fetch_pictures();
            }
            Msg::Line { line } => {
                let b = self.book.as_mut().unwrap();
                let fresh = line.seq > b.copied();
                let item = b.copy(line)?;
                let seq = b.copied();
                self.say(Msg::Have { seq });
                self.tell_item(item, fresh);
                self.tell_marks();
                self.fetch_pictures();
            }
            Msg::Have { seq } | Msg::Seen { seq } => {
                let b = self.book.as_mut().unwrap();
                let seq = seq.min(b.written());
                b.state.have = b.state.have.max(seq);
                if matches!(m, Msg::Seen { .. }) {
                    b.state.read = b.state.read.max(seq);
                }
                b.save()?;
                self.tell_marks();
            }
            Msg::Typing { on } => self.tell(json!({"typing": on})),
            Msg::Ring { call, video, help } => match &self.call {
                None => {
                    self.call = Some(Call::new(call, Stage::Ringing, false, video, help));
                    self.tell_call();
                }
                // Both called at once: that is a yes from both. The smaller number is the call.
                Some(c) if c.stage == Stage::Calling => {
                    if call < c.id {
                        let (video, help) = (c.video, c.help_first);
                        self.call = Some(Call::new(call, Stage::Ringing, false, video, help));
                        self.call.as_mut().unwrap().me.camera = video;
                    }
                    self.talk();
                }
                Some(_) => self.say(Msg::End { call, why: "busy".into() }),
            },
            Msg::Take { call } => {
                if let Some(c) = self.call.as_mut().filter(|c| c.id == call && c.stage == Stage::Calling) {
                    c.me.camera = c.video;
                    let help = c.help_first;
                    self.talk();
                    if help {
                        self.help(Help::Ask);
                    }
                }
            }
            Msg::End { call, why } => {
                if here(&self.call, call) {
                    let c = self.call.take().unwrap();
                    let why = ["ended", "declined", "busy", "missed", "lost", "left"].into_iter().find(|w| *w == why).unwrap_or("ended");
                    self.over(&c, why);
                }
            }
            Msg::Live { call, live } => {
                if here(&self.call, call) {
                    self.call.as_mut().unwrap().them = live;
                    self.show_theirs();
                    self.tell_call();
                }
            }
            Msg::Help { call, say } => {
                if here(&self.call, call) && self.call.as_ref().unwrap().stage == Stage::Talking {
                    self.they_help(say);
                }
            }
            Msg::Input { call, input } => {
                if here(&self.call, call) && self.call.as_ref().unwrap().help == Helping::Mine && input.fine() {
                    self.tell(json!({"input": input}));
                }
            }
            Msg::New => {}
        }
        Ok(())
    }

    fn show_theirs(&mut self) {
        let (Some(c), Some(m)) = (&self.call, &mut self.media) else { return };
        let t = c.them;
        for (kind, on) in [(media::CAMERA, t.camera), (media::SCREEN, t.screen), (media::SOUND, t.sound)] {
            if let Err(e) = block_in_place(|| m.show(kind, on)) {
                log::warn!("showing {kind}: {e:#}");
            }
        }
    }

    fn media_said(&mut self, h: Happened) {
        match h {
            Happened::Frame(name) => self.tell(json!({"frame": name})),
            Happened::Level(mine, l) => self.tell(json!({"level": {"mine": mine, "at": (l * 100.).round() / 100.}})),
            Happened::Broke { mine, kind, why } => {
                let Some(m) = &mut self.media else { return };
                if !block_in_place(|| m.stop(mine, kind)) {
                    return;
                }
                log::warn!("stopped: {mine} {kind} {why}");
                let words = match (mine, kind) {
                    (true, media::VOICE) => {
                        self.call.as_mut().unwrap().me.mic = false;
                        "No microphone works right now. You can still listen."
                    }
                    (true, media::CAMERA) => {
                        self.call.as_mut().unwrap().me.camera = false;
                        "The camera can’t be used right now. Another app may be using it."
                    }
                    (true, media::SCREEN) => {
                        self.screen(None, false);
                        "Screen sharing stopped."
                    }
                    (true, _) => {
                        self.call.as_mut().unwrap().me.sound = false;
                        "The computer’s sound stopped being shared."
                    }
                    (false, media::VOICE) => "No speaker works right now.",
                    (false, _) => {
                        return; // the clock tries again
                    }
                };
                self.tell(json!({"oops": words}));
                self.live();
            }
        }
    }

    fn tick(&mut self) {
        let Some(c) = &mut self.call else { return };
        match c.stage {
            Stage::Calling | Stage::Ringing if c.begun.elapsed() > RINGS => {
                let why = "missed";
                if c.mine {
                    self.end(why);
                } else if c.begun.elapsed() > RINGS + Duration::from_secs(3) {
                    // The caller gives up first, so a call answered at the last moment isn't cut off.
                    let c = self.call.take().unwrap();
                    self.over(&c, why);
                }
            }
            Stage::Talking => {
                if c.lost.is_some_and(|t| t.elapsed() > LOST) {
                    self.end("lost");
                    return;
                }
                let was = c.poor >= 4;
                let poor = self.media.as_mut().is_some_and(Media::tick) || self.line.silence() > Duration::from_secs(3);
                c.poor = if poor { (c.poor + 1).min(8) } else { c.poor.saturating_sub(1) };
                if was != (c.poor >= 4) {
                    self.tell_call();
                }
                self.show_theirs();
            }
            _ => {}
        }
    }
}

impl Call {
    fn new(id: u64, stage: Stage, mine: bool, video: bool, help_first: bool) -> Call {
        Call { id, stage, mine, video, help_first, since: 0, begun: Instant::now(), me: Live { mic: true, ..Live::default() }, whole: false, them: Live::default(), help: Helping::No, lost: None, poor: 0 }
    }
}

fn tidy(name: &str) -> String {
    let n: String = name.chars().filter(|c| !c.is_control()).take(40).collect();
    if n.trim().is_empty() { "The other laptop".into() } else { n.trim().into() }
}
