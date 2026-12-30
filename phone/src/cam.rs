//! The page a phone opens to be a camera, and the pictures it sends.

use crate::names;
use crate::net::{self, code, json, say, Answer, Identity};
use crate::video::{Kind, Screen, Unpacker};
use bytes::{Buf, Bytes};
use hyper::{body::Incoming, Method, Request};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::net::IpAddr;
use std::path::PathBuf;
use std::sync::{mpsc, Arc, Mutex};
use std::time::{Duration, Instant};

const PAGE: &str = include_str!("phone.html");
const MOST: usize = 2 << 20;

struct Phone { id: String, who: String, ip: IpAddr, next: u64, held: BTreeMap<u64, Bytes>, gap: Option<Instant>, last: Instant, key: bool, to: mpsc::SyncSender<Bytes> }
struct On { key: String, address: String, square: Vec<String>, ip: String, screen: Screen, phone: Option<Phone>, fps: f32, door: tokio::task::JoinHandle<()> }
impl Drop for On { fn drop(&mut self) { self.door.abort(); } }

pub struct Cam { dir: PathBuf, port: u16, tell: fn(Value), on: Mutex<Option<On>> }

impl Cam {
    pub fn new(dir: PathBuf, port: u16, tell: fn(Value)) -> Arc<Cam> { Arc::new(Cam { dir, port, tell, on: Mutex::default() }) }

    fn show(&self, problem: &str) {
        let v = match &*self.on.lock().unwrap() {
            Some(o) => json!({"on": true, "address": o.address, "square": o.square, "phone": o.phone.as_ref().map_or("", |p| &p.who), "fps": o.fps.round(), "problem": problem}),
            None => json!({"on": false, "address": "", "square": [], "phone": "", "fps": 0, "problem": problem}),
        };
        (self.tell)(json!({"camera": v}));
    }
    pub fn turn(self: &Arc<Self>, on: bool) {
        if !on { if let Some(o) = self.on.lock().unwrap().take() { o.screen.off(); } return self.show(""); }
        if self.on.lock().unwrap().is_some() { return self.show(""); }
        let problem = match self.start(None) { Ok(()) => "", Err(p) => p };
        self.show(problem);
    }
    fn start(self: &Arc<Self>, screen: Option<Screen>) -> Result<(), &'static str> {
        let ip = net::addresses().first().ok_or("offline")?.0.to_string();
        // Phones refuse certificates that last too long. The same one is used while the address stays, so the phone warns once.
        let id = Identity::load(&self.dir, "camera", &[ip.clone(), "bmcos.local".into()], 390).map_err(|_| "broken")?;
        let me = self.clone();
        let door = net::serve(self.port, &id, 24, move |ip, r| me.clone().answer(ip, r)).map_err(|_| "busy")?;
        let screen = match screen { Some(s) => s, None => {
            let s = match Screen::open() { Ok(s) => s, Err(e) => { eprintln!("camera: {e}"); door.abort(); return Err("driver") } };
            let to = s.clone();
            if let Ok(mut u) = Unpacker::start(Kind::Jpeg, move |f| to.waiting(f)) {
                std::thread::spawn(move || { let _ = u.give(include_bytes!("waiting.jpg")); drop(u.to.take()); std::thread::sleep(Duration::from_secs(4)); });
            }
            s
        } };
        let key = names::random(16);
        let address = format!("https://{ip}:{}/c/{key}", self.port);
        let q = qrcodegen::QrCode::encode_text(&address, qrcodegen::QrCodeEcc::Medium).map_err(|_| "broken")?;
        let square = (0..q.size()).map(|y| (0..q.size()).map(|x| if q.get_module(x, y) { '1' } else { '0' }).collect()).collect();
        *self.on.lock().unwrap() = Some(On { key, address, square, ip, screen, phone: None, fps: 0., door });
        Ok(())
    }

    /// Once every two seconds: is the phone still there, is the address still ours?
    pub async fn run(self: Arc<Self>) {
        loop {
            tokio::time::sleep(Duration::from_secs(2)).await;
            let mut moved = None;
            {
                let mut on = self.on.lock().unwrap();
                let Some(o) = on.as_mut() else { continue };
                let fps = o.screen.shown() as f32 / 2.;
                let gone = o.phone.as_ref().is_some_and(|p| p.last.elapsed() > Duration::from_secs(6));
                if gone { o.phone = None; }
                if o.screen.broken() { let was = on.take(); drop(on); drop(was); self.show("driver"); continue; }
                let same = !gone && fps == o.fps;
                o.fps = fps;
                if net::addresses().first().is_some_and(|a| a.0.to_string() != o.ip) { moved = on.take(); }
                else if same { continue; }
            }
            if let Some(o) = moved {
                let screen = o.screen.clone();
                drop(o);   // the camera stays; only the address is new
                tokio::time::sleep(Duration::from_millis(200)).await;
                if let Err(p) = self.start(Some(screen.clone())) { screen.off(); self.show(p); continue; }
            }
            self.show("");
        }
    }

    async fn answer(self: Arc<Self>, ip: IpAddr, r: Request<Incoming>) -> Answer {
        let path = r.uri().path().to_string();
        let ok = { let o = self.on.lock().unwrap(); path.strip_prefix("/c/").and_then(|p| p.get(..32)).is_some_and(|k| o.as_ref().is_some_and(|o| same(k, &o.key))) };
        if !ok { return say(404, "text/html; charset=utf-8", "<!doctype html><meta name=viewport content='width=device-width'><body style='font:17px system-ui;background:#0a1222;color:#e9eef7;padding:32px'>This link has ended. Scan the square code on your laptop again."); }
        let q = r.uri().query().map(str::to_string);
        let q = q.as_deref();
        match (r.method(), &path[35..]) {
            (&Method::GET, "") => {
                let mut a = say(200, "text/html; charset=utf-8", PAGE.replace("KEY/", &format!("{}/", &path[3..])));
                let h = a.headers_mut();
                h.insert("content-security-policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; media-src blob: mediastream:; connect-src 'self'; font-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'".parse().unwrap());
                h.insert("referrer-policy", "no-referrer".parse().unwrap());
                h.insert("permissions-policy", "camera=(self), microphone=(), screen-wake-lock=(self)".parse().unwrap());
                a
            }
            (&Method::GET, "/geist") => say(200, "font/woff2", &include_bytes!("geist.woff2")[..]),
            (&Method::POST, "/v") => {
                let (id, n) = (net::asked(q, "s"), net::asked(q, "n").parse::<u64>());
                let kind = match net::asked(q, "k").as_str() { "h264" => Kind::H264, "vp8" => Kind::Vp8, "jpeg" => Kind::Jpeg, _ => return code(400) };
                let (Ok(n), true) = (n, (8..=64).contains(&id.len())) else { return code(400) };
                let who = r.headers().get("user-agent").and_then(|a| a.to_str().ok()).map_or("Phone", |a| ["iPhone", "iPad", "Android"].into_iter().find(|w| a.contains(w)).unwrap_or("Phone")).to_string();
                let Some(b) = net::read(r.into_body(), MOST).await else { return code(400) };
                self.pictures(ip, id, who, kind, n, b)
            }
            (&Method::POST, "/bye") => {
                let id = net::asked(q, "s");
                { let mut on = self.on.lock().unwrap(); if let Some(o) = on.as_mut() { if o.phone.as_ref().is_some_and(|p| p.id == id) { o.phone = None; } } }
                self.show("");
                code(200)
            }
            _ => code(404),
        }
    }

    fn pictures(&self, ip: IpAddr, id: String, who: String, kind: Kind, n: u64, b: Bytes) -> Answer {
        let mut new = false;
        let key = {
            let mut on = self.on.lock().unwrap();
            let Some(o) = on.as_mut() else { return code(404) };
            if o.phone.as_ref().is_some_and(|p| p.id != id && p.ip != ip && p.last.elapsed() < Duration::from_secs(4)) { return code(409); }
            if !o.phone.as_ref().is_some_and(|p| p.id == id) {
                if n != 0 { return json(200, json!({"again": true})); }   // we don't know this one: start over
                let screen = o.screen.clone();
                let Ok(mut u) = Unpacker::start(kind, move |f| screen.show(f)) else { return code(500) };
                let (to, from) = mpsc::sync_channel::<Bytes>(40);
                std::thread::spawn(move || for f in from { if u.give(&f).is_err() { return; } });
                o.phone = Some(Phone { id, who, ip, next: 0, held: BTreeMap::new(), gap: None, last: Instant::now(), key: false, to });
                new = true;
            }
            let p = o.phone.as_mut().unwrap();
            p.last = Instant::now();
            // Parts can overtake each other on the way. They go in by number.
            if n >= p.next && p.held.len() < 32 { p.held.insert(n, b); }
            if p.gap.is_some_and(|g| g.elapsed() > Duration::from_secs(2)) { if let Some(f) = p.held.keys().next() { p.next = *f; p.key = true; } }
            let mut stuck = false;
            while let Some(mut b) = p.held.remove(&p.next) {
                p.next += 1;
                while b.len() >= 4 {
                    let l = b.get_u32() as usize;
                    if l > b.len() { return code(400); }
                    match p.to.try_send(b.split_to(l)) { Ok(()) => {} Err(mpsc::TrySendError::Full(_)) => p.key = true, Err(_) => stuck = true }
                }
            }
            p.gap = if p.held.is_empty() { None } else { p.gap.or(Some(Instant::now())) };
            let key = std::mem::take(&mut p.key);
            if stuck { o.phone = None; }     // the unpacker gave up; the phone starts over
            key
        };
        if new { self.show(""); }
        json(200, json!({"key": key}))
    }
}

fn same(a: &str, b: &str) -> bool { a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0, |d, (x, y)| d | (x ^ y)) == 0 }
