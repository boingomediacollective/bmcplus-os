//! Files both ways, in the language of the LocalSend app (github.com/localsend/protocol, version 2).

use crate::names::{self, Part};
use crate::net::{self, code, json, Answer, Identity, Line};
use bytes::Bytes;
use http_body_util::BodyExt;
use hyper::{body::Incoming, Method, Request};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, Mutex, Weak};
use std::time::{Duration, Instant, SystemTime};
use tokio::io::AsyncWriteExt;
use tokio::net::UdpSocket;
use tokio::sync::{oneshot, watch};

const GROUP: Ipv4Addr = Ipv4Addr::new(224, 0, 0, 167);
const API: &str = "/api/localsend/v2";
const MOST_FILES: usize = 5000;

#[derive(Clone)]
struct Near { ip: IpAddr, port: u16, name: String, model: String, kind: String, seen: Instant }
struct Ask { id: String, ip: IpAddr, answer: oneshot::Sender<bool> }
struct Want { token: String, name: Vec<String>, size: u64, sha: String, changed: Option<SystemTime>, begun: bool }

pub struct Me { pub name: String, pub folder: PathBuf, pub on: bool, pub locked: bool }

/// One lot of files coming in.
struct Lot { id: String, ip: IpAddr, who: String, folder: PathBuf, total: u64, count: usize, got: AtomicU64, stop: watch::Sender<bool>, inner: Mutex<LotInner> }
struct LotInner { want: HashMap<String, Want>, tops: HashMap<String, PathBuf>, saved: Vec<PathBuf>, failed: usize, last: Instant, told: Instant }

pub struct Share {
    id: Identity, port: u16, group_port: u16, tell: fn(Value), pub me: Mutex<Me>, near: Mutex<HashMap<String, Near>>, looking: Mutex<Option<Instant>>,
    ask: Mutex<Option<Ask>>, lot: Mutex<Option<Arc<Lot>>>, going: Mutex<HashMap<String, watch::Sender<bool>>>, open: Mutex<Option<tokio::task::JoinHandle<()>>>,
    offers: tokio::sync::Semaphore, spoke: Mutex<Option<Instant>>,
}

fn moving(tell: fn(Value), id: &str, out: bool, who: &str, name: &str, done: u64, total: u64, count: usize, state: &str, more: Value) {
    let mut v = json!({"id": id, "out": out, "who": who, "name": name, "done": done, "total": total, "count": count, "state": state});
    if let (Some(v), Value::Object(m)) = (v.as_object_mut(), more) { v.extend(m); }
    tell(json!({"moving": v}));
}

impl Share {
    pub fn new(id: Identity, port: u16, group_port: u16, tell: fn(Value)) -> Arc<Share> {
        Arc::new(Share { id, port, group_port, tell, me: Mutex::new(Me { name: "bmcOS".into(), folder: "/nonexistent".into(), on: false, locked: false }), near: Mutex::default(), looking: Mutex::default(), ask: Mutex::default(), lot: Mutex::default(), going: Mutex::default(), open: Mutex::default(), offers: tokio::sync::Semaphore::new(2), spoke: Mutex::default() })
    }
    fn about(&self, announce: Option<bool>) -> Value {
        let mut v = json!({"alias": self.me.lock().unwrap().name, "version": "2.1", "deviceModel": "bmcOS", "deviceType": "desktop", "fingerprint": self.id.print, "port": self.port, "protocol": "https", "download": false});
        if let Some(a) = announce { v["announce"] = json!(a); v["announcement"] = json!(a); }
        v
    }

    // ---- finding each other

    pub fn look(self: &Arc<Self>, on: bool) {
        *self.looking.lock().unwrap() = on.then(Instant::now);
        self.near.lock().unwrap().retain(|_, n| on && n.seen.elapsed() < Duration::from_secs(20));
        self.show();
    }
    fn show(&self) {
        let mut l: Vec<Value> = self.near.lock().unwrap().iter().map(|(p, n)| json!({"id": p, "name": n.name, "model": n.model, "kind": n.kind})).collect();
        l.sort_by_key(|n| n["name"].as_str().unwrap_or("").to_lowercase());
        (self.tell)(json!({"near": l}));
    }
    fn met(&self, print: &str, ip: IpAddr, v: &Value) -> bool {
        let print = print.to_uppercase();
        if print.len() != 64 || !print.bytes().all(|b| b.is_ascii_hexdigit()) || print == self.id.print || v["protocol"].as_str().is_some_and(|p| p != "https") { return false; }
        let word = |k: &str| names::shown(v[k].as_str().unwrap_or(""), 40);
        let n = Near { ip, port: v["port"].as_u64().and_then(|p| u16::try_from(p).ok()).filter(|p| *p > 0).unwrap_or(53317), name: Some(word("alias")).filter(|n| !n.is_empty()).unwrap_or("Phone".into()), model: word("deviceModel"), kind: word("deviceType"), seen: Instant::now() };
        let mut near = self.near.lock().unwrap();
        if near.len() >= 200 && !near.contains_key(&print) { return false; }
        let new = near.get(&print).map_or(true, |o| (o.ip, o.port, &o.name) != (n.ip, n.port, &n.name));
        near.insert(print, n);
        drop(near);
        if new && self.looking.lock().unwrap().is_some() { self.show(); }
        true
    }

    /// Opens or closes to match what was chosen, and keeps everything tidy. Runs for as long as the program does.
    pub async fn run(self: Arc<Self>) {
        let (mut air, mut on_air, mut tick, mut told) = (None::<Arc<UdpSocket>>, vec![], 0u32, String::new());
        let mut hear: Option<tokio::task::JoinHandle<()>> = None;
        loop {
            let looking = self.looking.lock().unwrap().is_some();
            let want = looking || self.me.lock().unwrap().on;
            let mut problem = "";
            if want {
                let dead = self.open.lock().unwrap().as_ref().map_or(true, |j| j.is_finished());
                if dead {
                    let me = self.clone();
                    match net::serve(self.port, &self.id, 48, move |ip, r| me.clone().answer(ip, r)) { Ok(j) => *self.open.lock().unwrap() = Some(j), Err(_) => problem = "busy" }
                }
                let now = net::addresses();
                if (air.is_none() || now != on_air) && problem.is_empty() {
                    if let Some(h) = hear.take() { h.abort(); }
                    air = self.listen(&now).ok().map(Arc::new);
                    on_air = now;
                    if let Some(s) = air.clone() { hear = Some(tokio::spawn(self.clone().hear(s))); tick = 0; }
                }
                if let Some(s) = &air { if tick == 0 || (looking && tick % 4 == 0) { self.call(s, &on_air).await; } }
                if looking && tick % 4 == 0 {
                    let mut near = self.near.lock().unwrap();
                    let before = near.len();
                    near.retain(|_, n| n.seen.elapsed() < Duration::from_secs(25));
                    let fewer = near.len() < before;
                    drop(near);
                    if fewer { self.show(); }
                }
                if on_air.is_empty() && problem.is_empty() { problem = "offline"; }
            } else {
                if let Some(j) = self.open.lock().unwrap().take() { j.abort(); }
                if let Some(h) = hear.take() { h.abort(); }
                air = None;
            }
            if problem != told { told = problem.into(); (self.tell)(json!({"share": {"problem": problem}})); }
            let old = self.lot.lock().unwrap().clone().filter(|l| l.inner.lock().unwrap().last.elapsed() > Duration::from_secs(60));
            if let Some(l) = old { self.end(&l, "failed"); }
            tick = tick.wrapping_add(1);
            tokio::time::sleep(Duration::from_secs(1)).await;
        }
    }
    fn listen(&self, on: &[(Ipv4Addr, u32)]) -> std::io::Result<UdpSocket> {
        let s = socket2::Socket::new(socket2::Domain::IPV4, socket2::Type::DGRAM, None)?;
        s.set_reuse_address(true)?;
        s.set_nonblocking(true)?;
        s.set_multicast_loop_v4(true)?;
        s.bind(&SocketAddr::from((GROUP, self.group_port)).into())?;   // only what is sent to the group
        for (a, _) in on { let _ = s.join_multicast_v4(&GROUP, a); }
        UdpSocket::from_std(s.into())
    }
    async fn call(&self, _air: &UdpSocket, on: &[(Ipv4Addr, u32)]) { for (a, _) in on { self.shout(*a, true); } }
    fn shout(&self, from: Ipv4Addr, announce: bool) {
        let go = || -> std::io::Result<()> {
            let s = socket2::Socket::new(socket2::Domain::IPV4, socket2::Type::DGRAM, None)?;
            s.set_multicast_if_v4(&from)?;
            s.bind(&SocketAddr::from((from, 0)).into())?;
            s.send_to(self.about(Some(announce)).to_string().as_bytes(), &SocketAddr::from((GROUP, self.group_port)).into())?;
            Ok(())
        };
        let _ = go();
    }
    async fn hear(self: Arc<Self>, air: Arc<UdpSocket>) {
        let few = Arc::new(tokio::sync::Semaphore::new(6));
        let mut b = vec![0; 4096];
        loop {
            let Ok((n, from)) = air.recv_from(&mut b).await else { tokio::time::sleep(Duration::from_millis(200)).await; continue };
            let Ok(v) = serde_json::from_slice::<Value>(&b[..n]) else { continue };
            let print = v["fingerprint"].as_str().unwrap_or("").to_string();
            if !self.met(&print, from.ip(), &v) || !(v["announce"] == true || v["announcement"] == true) { continue; }
            let Ok(seat) = few.clone().try_acquire_owned() else { continue };
            let me = self.clone();
            tokio::spawn(async move {
                let _seat = seat;
                let port = v["port"].as_u64().and_then(|p| u16::try_from(p).ok()).unwrap_or(53317);
                if !me.greet((from.ip(), port).into(), Duration::from_secs(3)).await {
                    if let Some((a, _)) = net::addresses().first() { me.shout(*a, false); }
                }
            });
        }
    }
    /// Says who we are, and hears who they are.
    async fn greet(&self, to: SocketAddr, wait: Duration) -> bool {
        let r = tokio::time::timeout(wait, async {
            let mut l = Line::open(to, wait).await.ok()?;
            let (c, b) = l.tell(&format!("{API}/register"), &self.about(None)).await.ok()?;
            let mut v: Value = serde_json::from_slice(&b).ok().filter(|_| c == 200)?;
            v["port"] = json!(to.port());
            self.met(&l.print, to.ip(), &v);
            Some(())
        }).await;
        matches!(r, Ok(Some(())))
    }
    /// Some routers keep devices from hearing each other's calls. Then we knock on every door of the home network.
    pub async fn knock(self: Arc<Self>) {
        let seats = Arc::new(tokio::sync::Semaphore::new(40));
        let mut all = tokio::task::JoinSet::new();
        for (a, mask) in net::addresses().into_iter().take(2) {
            if !a.is_private() { continue; }
            let (base, mask) = (u32::from(a), mask | 0xffff_ff00);
            for n in 1..=(!mask).max(1) - 1 {
                let to = Ipv4Addr::from(base & mask | n);
                if to == a { continue; }
                let (me, seats) = (self.clone(), seats.clone());
                all.spawn(async move { let _s = seats.acquire().await; me.greet((to, me.port).into(), Duration::from_millis(1500)).await });
            }
        }
        while all.join_next().await.is_some() {}
        (self.tell)(json!({"knocked": true}));
    }

    // ---- receiving

    async fn answer(self: Arc<Self>, ip: IpAddr, r: Request<Incoming>) -> Answer {
        let path = r.uri().path().to_string();
        let q = r.uri().query().map(str::to_string);
        let q = q.as_deref();
        match (r.method(), path.strip_prefix("/api/localsend/").unwrap_or("")) {
            (&Method::GET, "v1/info" | "v2/info") => json(200, self.about(None)),
            (&Method::POST, "v2/register" | "v1/register") => {
                let Some(v) = net::read(r.into_body(), 16 << 10).await.and_then(|b| serde_json::from_slice::<Value>(&b).ok()) else { return code(400) };
                self.met(v["fingerprint"].as_str().unwrap_or(""), ip, &v);
                json(200, self.about(None))
            }
            (&Method::POST, "v2/prepare-upload") => self.offered(ip, r).await,
            (&Method::POST, "v2/upload") => {
                let (s, f, t) = (net::asked(q, "sessionId"), net::asked(q, "fileId"), net::asked(q, "token"));
                if s.is_empty() || f.is_empty() || t.is_empty() { return code(400); }
                let Some(lot) = self.lot.lock().unwrap().clone().filter(|l| l.id == s && l.ip == ip) else { return code(403) };
                self.take(lot, &f, &t, r.into_body()).await
            }
            (&Method::POST, "v2/cancel") => {
                let s = net::asked(q, "sessionId");
                let lot = self.lot.lock().unwrap().clone().filter(|l| l.ip == ip && l.id == s);
                if let Some(l) = lot { self.end(&l, "stopped"); }
                // Called off before anyone said yes: the sender has no session to name yet.
                let ask = { let mut a = self.ask.lock().unwrap(); if a.as_ref().is_some_and(|a| a.ip == ip) { a.take() } else { None } };
                if let Some(a) = ask { (self.tell)(json!({"gone": a.id})); }
                code(200)
            }
            _ => code(404),
        }
    }

    async fn offered(self: Arc<Self>, ip: IpAddr, r: Request<Incoming>) -> Answer {
        let (on, locked, folder) = { let m = self.me.lock().unwrap(); (m.on || self.looking.lock().unwrap().is_some(), m.locked, m.folder.clone()) };
        if !on || locked { return code(403); }
        if self.busy() { return code(409); }
        // Nobody has said yes to this device yet, so it gets little room, and few get it at once.
        let Ok(seat) = self.offers.try_acquire() else { return code(429) };
        let Some(v) = net::read(r.into_body(), 4 << 20).await.and_then(|b| serde_json::from_slice::<Value>(&b).ok()) else { return code(400) };
        let Some(files) = v["files"].as_object().filter(|f| !f.is_empty() && f.len() <= MOST_FILES) else { return code(400) };
        let who = Some(names::shown(v["info"]["alias"].as_str().unwrap_or(""), 40)).filter(|n| !n.is_empty()).unwrap_or("A phone".into());

        // A message is a text "file" that is already here.
        if let (1, Some(f)) = (files.len(), files.values().next()) {
            if let (Some(t), true) = (f["preview"].as_str(), f["fileType"].as_str().is_some_and(|t| t.starts_with("text/"))) {
                // Messages come without a question, so not more often than somebody types them.
                { let mut l = self.spoke.lock().unwrap(); if l.is_some_and(|l| l.elapsed() < Duration::from_secs(2)) { return code(429); } *l = Some(Instant::now()); }
                let t: String = t.chars().filter(|c| !c.is_control() || *c == '\n' || *c == '\t').take(20000).collect();
                (self.tell)(json!({"text": {"who": who, "text": t}}));
                return json(204, Value::Null);
            }
        }
        let mut want = HashMap::new();
        for (id, f) in files {
            let (Some(name), Some(size)) = (f["fileName"].as_str(), f["size"].as_u64()) else { return code(400) };
            let changed = f["metadata"]["modified"].as_str().and_then(|t| time::OffsetDateTime::parse(t, &time::format_description::well_known::Rfc3339).ok()).map(SystemTime::from).filter(|t| *t <= SystemTime::now());
            want.insert(id.clone(), Want { token: names::random(16), name: names::parts(name), size, sha: f["sha256"].as_str().unwrap_or("").to_lowercase(), changed, begun: false });
        }
        let Some(total) = want.values().try_fold(0u64, |a, w| a.checked_add(w.size)) else { return code(400) };
        if names::room(&folder).is_some_and(|r| r < total.saturating_add(200 << 20)) {
            (self.tell)(json!({"full": {"who": who, "size": total}}));
            return code(500);
        }
        drop((v, seat));
        let mut list: Vec<String> = want.values().map(|w| w.name.join("/")).collect();
        list.sort();
        list.truncate(4);
        let (tx, rx) = oneshot::channel();
        let id = names::random(8);
        {
            let mut a = self.ask.lock().unwrap();
            if a.is_some() { return code(409); }
            *a = Some(Ask { id: id.clone(), ip, answer: tx });
        }
        // If the phone hangs up, this whole answer is dropped and the question goes away with it.
        let _gone = Gone(Arc::downgrade(&self), id.clone());
        (self.tell)(json!({"ask": {"id": id, "who": who, "names": list, "count": want.len(), "size": total}}));
        if !matches!(tokio::time::timeout(Duration::from_secs(120), rx).await, Ok(Ok(true))) { return code(403); }

        let lot = Arc::new(Lot { id: names::random(16), ip, who, folder, total, count: want.len(), got: AtomicU64::new(0), stop: watch::channel(false).0,
            inner: Mutex::new(LotInner { want, tops: HashMap::new(), saved: vec![], failed: 0, last: Instant::now(), told: Instant::now() }) });
        let tokens: HashMap<String, String> = lot.inner.lock().unwrap().want.iter().map(|(k, w)| (k.clone(), w.token.clone())).collect();
        {
            let mut l = self.lot.lock().unwrap();
            if l.is_some() { return code(409); }
            *l = Some(lot.clone());
        }
        self.show_lot(&lot, "going", Value::Null);
        json(200, json!({"sessionId": lot.id, "files": tokens}))
    }
    fn busy(&self) -> bool { self.ask.lock().unwrap().is_some() || self.lot.lock().unwrap().is_some() }
    pub fn decide(&self, id: &str, yes: bool) {
        let a = { let mut a = self.ask.lock().unwrap(); if a.as_ref().is_some_and(|a| a.id == id) { a.take() } else { None } };
        if let Some(a) = a { let _ = a.answer.send(yes); }
    }
    fn show_lot(&self, l: &Lot, state: &str, more: Value) { moving(self.tell, &l.id, false, &l.who, "", l.got.load(Relaxed), l.total, l.count, state, more); }

    async fn take(&self, lot: Arc<Lot>, id: &str, token: &str, body: Incoming) -> Answer {
        let (name, size, sha, changed) = {
            let mut i = lot.inner.lock().unwrap();
            let Some(w) = i.want.get_mut(id).filter(|w| w.token == token && !w.begun) else { return code(403) };
            w.begun = true;
            (w.name.clone(), w.size, w.sha.clone(), w.changed)
        };
        let mut done = Done { share: self, lot: &lot, saved: None };   // also counts when the phone hangs up halfway
        let r = self.write(&lot, &name, size, &sha, changed, body).await;
        match r { Ok(p) => { done.saved = Some(p); drop(done); code(200) } Err(c) => { drop(done); code(c) } }
    }
    async fn write(&self, lot: &Lot, name: &[String], size: u64, sha: &str, changed: Option<SystemTime>, mut body: Incoming) -> Result<PathBuf, u16> {
        let mut folder = lot.folder.clone();
        if let [top, rest @ .., _] = name {
            let mut i = lot.inner.lock().unwrap();
            folder = match i.tops.get(top) { Some(p) => p.clone(), None => { let p = names::new_folder(&folder, top).map_err(|_| 500u16)?; i.tops.insert(top.clone(), p.clone()); p } };
            for r in rest { folder.push(r); }
            std::fs::create_dir_all(&folder).map_err(|_| 500u16)?;
        }
        let mut part = Part::new(&folder).map_err(|_| 500u16)?;
        let mut f = tokio::fs::File::from_std(part.file.take().unwrap());
        f.set_max_buf_size(1 << 20);
        let (mut got, mut sum, mut stop) = (0u64, Sha256::new(), lot.stop.subscribe());
        loop {
            let next = tokio::select! { n = tokio::time::timeout(Duration::from_secs(45), body.frame()) => n.map_err(|_| 500u16)?, _ = stop.wait_for(|s| *s) => return Err(500) };
            let Some(frame) = next else { break };
            let Ok(b) = frame.map_err(|_| 500u16)?.into_data() else { continue };
            got += b.len() as u64;
            if got > size { return Err(400); }
            if !sha.is_empty() { sum.update(&b); }
            f.write_all(&b).await.map_err(|_| 500u16)?;
            lot.got.fetch_add(b.len() as u64, Relaxed);
            let mut i = lot.inner.lock().unwrap();
            i.last = Instant::now();
            if i.told.elapsed() > Duration::from_millis(200) { i.told = Instant::now(); drop(i); self.show_lot(lot, "going", Value::Null); }
        }
        f.flush().await.map_err(|_| 500u16)?;
        if got != size { return Err(400); }
        if !sha.is_empty() && names::hex(&sum.finalize()) != sha { return Err(422); }
        let f = f.into_std().await;
        if let Some(t) = changed { let _ = f.set_modified(t); }
        drop(f);
        part.keep(name.last().unwrap()).map_err(|_| 500)
    }
    fn end(&self, lot: &Arc<Lot>, state: &str) {
        {
            let mut l = self.lot.lock().unwrap();
            if !l.as_ref().is_some_and(|l| Arc::ptr_eq(l, lot)) { return; }
            *l = None;
        }
        let _ = lot.stop.send(true);
        let (saved, failed) = { let i = lot.inner.lock().unwrap(); (i.saved.clone(), lot.count - i.saved.len()) };
        // One thing to show: the file, or the new folder it all went into.
        let tops: Vec<PathBuf> = { let i = lot.inner.lock().unwrap(); i.tops.values().cloned().collect() };
        let loose: Vec<&PathBuf> = saved.iter().filter(|p| !tops.iter().any(|t| p.starts_with(t))).collect();
        let paths: Vec<String> = loose.iter().map(|p| p.to_string_lossy().into_owned()).chain(tops.iter().map(|p| p.to_string_lossy().into_owned())).take(50).collect();
        self.show_lot(lot, state, json!({"saved": saved.len(), "failed": failed, "paths": paths}));
    }

    // ---- sending

    pub fn stop(&self, id: &str) {
        if let Some(s) = self.going.lock().unwrap().get(id) { let _ = s.send(true); }
        let lot = self.lot.lock().unwrap().clone().filter(|l| l.id == id);
        if let Some(l) = lot { self.end(&l, "stopped"); }
    }
    pub async fn send(self: Arc<Self>, to: String, paths: Vec<PathBuf>, text: String, id: String) {
        let Some(near) = self.near.lock().unwrap().get(&to).cloned() else {
            return moving(self.tell, &id, true, "", "", 0, 0, 0, "failed", json!({"why": "gone"}));
        };
        let (tx, mut rx) = watch::channel(false);
        self.going.lock().unwrap().insert(id.clone(), tx);
        let state = Mutex::new((0u64, 0u64, 0usize));
        let r = tokio::select! { r = self.push(&to, &near, paths, text, &id, &state) => r, _ = rx.wait_for(|s| *s) => Err("stopped") };
        self.going.lock().unwrap().remove(&id);
        let (done, total, count) = *state.lock().unwrap();
        match r {
            Ok(()) => moving(self.tell, &id, true, &near.name, "", total, total, count, "done", Value::Null),
            Err("stopped") => moving(self.tell, &id, true, &near.name, "", done, total, count, "stopped", Value::Null),
            Err(why) => moving(self.tell, &id, true, &near.name, "", done, total, count, "failed", json!({"why": why})),
        }
    }
    async fn push(&self, print: &str, near: &Near, paths: Vec<PathBuf>, text: String, id: &str, state: &Mutex<(u64, u64, usize)>) -> Result<(), &'static str> {
        let list = if text.is_empty() { tokio::task::spawn_blocking(move || gather(&paths)).await.map_err(|_| "files")?.ok_or("files")? } else { vec![] };
        let mut files = serde_json::Map::new();
        for (n, (p, name, size)) in list.iter().enumerate() {
            let mut f = json!({"id": n.to_string(), "fileName": name, "size": size, "fileType": names::kind(name)});
            if let Some(t) = p.metadata().ok().and_then(|m| m.modified().ok()).and_then(|t| time::OffsetDateTime::from(t).replace_nanosecond(0).ok()) {
                f["metadata"] = json!({"modified": format!("{:04}-{:02}-{:02}T{:02}:{:02}:{:02}Z", t.year(), t.month() as u8, t.day(), t.hour(), t.minute(), t.second())});
            }
            files.insert(n.to_string(), f);
        }
        if !text.is_empty() { files.insert("0".into(), json!({"id": "0", "fileName": "Message.txt", "size": text.len(), "fileType": "text/plain", "preview": text})); }
        let (count, total) = (files.len(), if text.is_empty() { list.iter().map(|f| f.2).sum() } else { text.len() as u64 });
        *state.lock().unwrap() = (0, total, count);
        moving(self.tell, id, true, &near.name, "", 0, total, count, "asking", Value::Null);
        let at = SocketAddr::from((near.ip, near.port));
        let mut line = Line::open(at, Duration::from_secs(6)).await.map_err(|_| "gone")?;
        if line.print != print { return Err("other"); }   // someone else answers at that address
        let mut about = self.about(None);
        about["announce"] = Value::Null;
        let mut hang = HangUp { at, print: print.into(), session: Some(String::new()) };   // tells the phone when we stop
        let (c, b) = tokio::time::timeout(Duration::from_secs(180), line.tell(&format!("{API}/prepare-upload"), &json!({"info": about, "files": files}))).await.map_err(|_| "quiet")?.map_err(|_| "lost")?;
        match c { 200 => {} 204 => { hang.session = None; return Ok(()) } other => { hang.session = None; return Err(match other { 401 => "pin", 403 => "no", 409 => "busy", _ => "lost" }) } }
        let v: Value = serde_json::from_slice(&b).map_err(|_| "lost")?;
        let session = v["sessionId"].as_str().ok_or("lost")?.to_string();
        hang.session = Some(session.clone());
        for (n, (p, name, size)) in list.iter().enumerate() {
            let Some(token) = v["files"][n.to_string()].as_str() else { state.lock().unwrap().0 += size; continue };   // they didn't want this one
            let path = format!("{API}/upload?sessionId={}&fileId={n}&token={}", net::quoted(&session), net::quoted(token));
            let before = state.lock().unwrap().0;
            let mut tries = 0;
            loop {
                let (tell, id, who, name) = (self.tell, id.to_string(), near.name.clone(), name.clone());
                let mut told = Instant::now();
                let body = FileBody::open(p, *size, move |done| if told.elapsed() > Duration::from_millis(200) { told = Instant::now(); moving(tell, &id, true, &who, &name, before + done, total, count, "going", Value::Null); }).await.map_err(|_| "files")?;
                match line.post(&path, names::kind(p.to_str().unwrap_or("")), *size, body.boxed()).await {
                    Ok((200 | 204, _)) => break,
                    Ok((403 | 409, _)) => return Err("stopped"),
                    Ok(_) => return Err("lost"),
                    // The phone may close the line between two files. A file that was begun is refused the second time, so this can't double it.
                    Err(_) if tries == 0 => { tries = 1; line = Line::open(at, Duration::from_secs(6)).await.map_err(|_| "lost")?; if line.print != print { return Err("other"); } }
                    Err(_) => return Err("lost"),
                }
            }
            state.lock().unwrap().0 = before + size;
        }
        hang.session = None;
        Ok(())
    }
}

/// The question on screen goes away with the phone that asked.
struct Gone(Weak<Share>, String);
impl Drop for Gone {
    fn drop(&mut self) {
        let Some(s) = self.0.upgrade() else { return };
        let mut a = s.ask.lock().unwrap();
        if a.as_ref().is_some_and(|a| a.id == self.1) { *a = None; drop(a); (s.tell)(json!({"gone": self.1})); }
    }
}
struct Done<'a> { share: &'a Share, lot: &'a Arc<Lot>, saved: Option<PathBuf> }
impl Drop for Done<'_> {
    fn drop(&mut self) {
        let over = {
            let mut i = self.lot.inner.lock().unwrap();
            i.last = Instant::now();
            match self.saved.take() { Some(p) => i.saved.push(p), None => i.failed += 1 }
            i.saved.len() + i.failed >= self.lot.count
        };
        if over { let bad = self.lot.inner.lock().unwrap().failed > 0; self.share.end(self.lot, if bad { "failed" } else { "done" }); }
    }
}
struct HangUp { at: SocketAddr, print: String, session: Option<String> }
impl Drop for HangUp {
    fn drop(&mut self) {
        let Some(s) = self.session.take() else { return };
        let (at, print) = (self.at, self.print.clone());
        tokio::spawn(async move {
            let Ok(mut l) = Line::open(at, Duration::from_secs(4)).await else { return };
            if l.print == print { let _ = tokio::time::timeout(Duration::from_secs(4), l.tell(&(format!("{API}/cancel") + &if s.is_empty() { String::new() } else { format!("?sessionId={}", net::quoted(&s)) }), &json!({}))).await; }
        });
    }
}

/// Everything to send: files, and folders with what is in them. Links are left out; they could lead anywhere.
fn gather(paths: &[PathBuf]) -> Option<Vec<(PathBuf, String, u64)>> {
    fn add(p: &Path, name: String, out: &mut Vec<(PathBuf, String, u64)>, deep: u32) -> Option<()> {
        let m = if deep == 0 { p.metadata() } else { p.symlink_metadata() }.ok()?;
        if m.is_file() { out.push((p.into(), name, m.len())); }
        else if m.is_dir() && deep < 20 {
            let mut l: Vec<_> = std::fs::read_dir(p).ok()?.flatten().collect();
            l.sort_by_key(|e| e.file_name());
            for e in l { let n = e.file_name().to_string_lossy().into_owned(); if !n.starts_with('.') { add(&e.path(), format!("{name}/{n}"), out, deep + 1); } }
        }
        (out.len() <= MOST_FILES).then_some(())
    }
    let mut out = vec![];
    for p in paths { add(p, p.file_name()?.to_string_lossy().into_owned(), &mut out, 0)?; }
    (!out.is_empty()).then_some(out)
}

/// A file as the body of a request, read as fast as it goes out.
struct FileBody<F> { file: tokio::fs::File, left: u64, size: u64, buf: Vec<u8>, tell: F }
impl<F: FnMut(u64) + Send + Sync + Unpin + 'static> FileBody<F> {
    async fn open(p: &Path, size: u64, tell: F) -> std::io::Result<Self> {
        let mut file = tokio::fs::File::open(p).await?;
        file.set_max_buf_size(256 << 10);
        Ok(FileBody { file, left: size, size, buf: vec![0; 256 << 10], tell })
    }
    fn boxed(self) -> net::Body { BodyExt::boxed(self) }
}
impl<F: FnMut(u64) + Unpin> hyper::body::Body for FileBody<F> {
    type Data = Bytes;
    type Error = Box<dyn std::error::Error + Send + Sync>;
    fn poll_frame(mut self: std::pin::Pin<&mut Self>, cx: &mut std::task::Context<'_>) -> std::task::Poll<Option<Result<hyper::body::Frame<Bytes>, Self::Error>>> {
        use std::task::Poll::*;
        if self.left == 0 { return Ready(None); }
        let me = &mut *self;
        let most = me.left.min(me.buf.len() as u64) as usize;
        let mut b = tokio::io::ReadBuf::new(&mut me.buf[..most]);
        match tokio::io::AsyncRead::poll_read(std::pin::Pin::new(&mut me.file), cx, &mut b) {
            Pending => Pending,
            Ready(Err(e)) => Ready(Some(Err(e.into()))),
            Ready(Ok(())) if b.filled().is_empty() => Ready(Some(Err("the file got shorter".into()))),
            Ready(Ok(())) => { let b = Bytes::copy_from_slice(b.filled()); me.left -= b.len() as u64; (me.tell)(me.size - me.left); Ready(Some(Ok(hyper::body::Frame::data(b)))) }
        }
    }
    fn size_hint(&self) -> hyper::body::SizeHint { hyper::body::SizeHint::with_exact(self.left) }
}
