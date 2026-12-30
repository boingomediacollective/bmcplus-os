//! The service: keeps the choices, answers the desktop, and acts on what the checker says.

use crate::fire::{self, Net, Port};
use crate::jail::{now, Jail};
use crate::judge::{self, Verdict, Worker};
use crate::list::List;
use crate::sys;
use crate::watch::{self, Do, Hit, Queue};
use serde_json::{json, Value};
use std::collections::{BTreeSet, HashMap};
use std::fs::{self, File};
use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering::SeqCst};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

pub const SOCKET: &str = "/run/bmcplus/guard.sock";
const LIST_JOB: &str = "bmcplus-guard-list.service";

pub struct Places { pub uid: u32, pub worker: u32, pub home: PathBuf, pub roots: Vec<PathBuf>, pub media: Vec<PathBuf>, pub watched: Vec<PathBuf>, pub dir: PathBuf, pub run: PathBuf, pub model: PathBuf, pub socket: PathBuf, pub lock: PathBuf, pub fire: bool }

impl Places {
    fn list(&self) -> PathBuf {
        if self.on_stick() { "/var/lib/bmcplus/space/guard-list/list".into() } else { self.dir.with_file_name("guard-list").join("list") }
    }
    fn live(&self) -> bool { self.run.join("live").exists() }
    /// From the USB with nothing saved, a list would only fill the memory.
    fn no_room(&self) -> bool { self.live() && !self.on_stick() && !self.run.join("kept").exists() }
    fn on_stick(&self) -> bool { self.live() && fs::read_to_string(self.run.join("space")).map_or(false, |s| s.trim() == "stick") }
}

#[derive(Default)]
struct Inner {
    defender: bool, firewall: bool, strict: bool, fire_ok: bool, ssh: bool,
    ports: Vec<Port>, home: BTreeSet<String>, asked: BTreeSet<String>, allowed: BTreeSet<String>,
    found: Vec<Value>, checked: u64, last_scan: u64,
    nets: Vec<Net>, paused: Option<Value>, getting: bool, list: Option<(u64, u64)>, scan: Option<(u64, u64)>,
}

pub struct Core {
    pub places: Places, pub queue: Queue, jail: Jail, s: Mutex<Inner>, watchers: Mutex<Vec<UnixStream>>,
    quick: Mutex<Worker>, slow: Mutex<Worker>, seen: Mutex<HashMap<(u64, u64), (i64, i64, u64, Verdict)>>, on: AtomicBool, stop_scan: AtomicBool, model: bool, talking: AtomicUsize,
}

fn words(v: &Value) -> BTreeSet<String> { v.as_array().into_iter().flatten().filter_map(|x| x.as_str().map(String::from)).collect() }
fn yes() -> Value { json!({"ok": true}) }
fn no(why: &str) -> Value { json!({"problem": why}) }

impl Core {
    pub fn new(places: Places) -> Core {
        let v: Value = fs::read(places.dir.join("choices.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or(Value::Null);
        let on = |k: &str, d: bool| v[k].as_bool().unwrap_or(d);
        let s = Inner {
            defender: on("defender", true), firewall: on("firewall", true), strict: on("strict", false),
            ports: v["ports"].as_array().into_iter().flatten().filter_map(fire::port_from).collect(),
            home: words(&v["home"]), asked: words(&v["asked"]), allowed: words(&v["allowed"]),
            found: v["found"].as_array().cloned().unwrap_or_default(), last_scan: v["last_scan"].as_u64().unwrap_or(0),
            paused: fs::read(places.run.join("guard/paused.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()), ..Default::default()
        };
        let list = places.list().to_string_lossy().into_owned();
        let model = places.model.to_string_lossy().into_owned();
        Core {
            queue: Queue::default(), jail: Jail { dir: places.dir.join("aside"), roots: places.roots.iter().chain(&places.media).cloned().collect(), uid: places.uid },
            on: AtomicBool::new(s.defender), s: Mutex::new(s), watchers: Mutex::default(), quick: Mutex::new(Worker::new(&list, &model, false, places.worker)), slow: Mutex::new(Worker::new(&list, &model, true, places.worker)),
            seen: Mutex::default(), stop_scan: AtomicBool::new(false), model: places.model.exists(), talking: AtomicUsize::new(0), places,
        }
    }
    pub fn on(&self) -> bool { self.on.load(SeqCst) }

    fn save(&self, s: &Inner) {
        let v = json!({"defender": s.defender, "firewall": s.firewall, "strict": s.strict, "ports": s.ports.iter().map(fire::port_to).collect::<Vec<_>>(), "home": s.home, "asked": s.asked, "allowed": s.allowed, "found": s.found, "last_scan": s.last_scan});
        let (part, whole) = (self.places.dir.join("choices.part"), self.places.dir.join("choices.json"));
        let r = File::create(&part).and_then(|mut f| { f.write_all(v.to_string().as_bytes())?; f.sync_all() }).and_then(|_| fs::rename(part, whole));
        if let Err(e) = r { eprintln!("can't keep the choices: {e}"); }
    }

    // ---- Telling the desktop

    pub fn state(&self) -> Value {
        let s = self.s.lock().unwrap();
        let list = match s.list {
            Some((n, t)) => json!({"state": "ready", "count": n, "time": t}),
            None if self.places.no_room() => json!({"state": "usb"}),
            None => json!({"state": if s.getting { "getting" } else { "waiting" }}),
        };
        let mut list = list;
        list["getting"] = json!(s.getting);
        let nets: Vec<Value> = s.nets.iter().map(|n| json!({"id": n.id, "name": n.name, "wifi": n.wifi, "open": n.open, "home": s.home.contains(&n.id), "asked": s.asked.contains(&n.id)})).collect();
        json!({
            "defender": s.defender, "model": self.model, "list": list, "checked": s.checked, "waiting": self.queue.len(), "last_scan": s.last_scan,
            "scan": s.scan.map(|(d, f)| json!({"done": d, "found": f})),
            "firewall": s.firewall, "firewall_ok": s.fire_ok, "strict": s.strict, "ssh": s.ssh, "ports": s.ports.iter().map(fire::port_to).collect::<Vec<_>>(), "networks": nets,
            "aside": self.jail.all(), "found": s.found, "paused": s.paused,
        })
    }
    fn push(&self, v: Value) {
        let line = v.to_string() + "\n";
        // A desktop that doesn't read is dropped instead of waited for.
        self.watchers.lock().unwrap().retain_mut(|w| w.write_all(line.as_bytes()).is_ok());
    }
    pub fn tell(&self) { let s = self.state(); self.push(json!({"state": s})); }
    fn note(&self, kind: &str, title: &str, body: &str) {
        eprintln!("{title} {body}");
        self.push(json!({"note": {"kind": kind, "title": title, "body": body}}));
    }

    // ---- Checking files

    fn verdict(&self, f: &File, quick: bool) -> Verdict {
        let Ok(m) = f.metadata() else { return Verdict::unread() };
        let key = (m.dev(), m.ino());
        if let Some((s, ns, size, v)) = self.seen.lock().unwrap().get(&key) {
            if (*s, *ns, *size) == (m.ctime(), m.ctime_nsec(), m.size()) { return v.clone(); }
        }
        let v = if quick { &self.quick } else { &self.slow }.lock().unwrap().ask(f, true, Duration::from_secs(if quick { 25 } else { 120 }));
        if v.word != "unread" {
            let mut seen = self.seen.lock().unwrap();
            if seen.len() > 50_000 { seen.clear(); }
            seen.insert(key, (m.ctime(), m.ctime_nsec(), m.size(), v.clone()));
            self.s.lock().unwrap().checked += 1;
        }
        v
    }

    /// Looks at one file and acts. Some(sentence) when it must not run.
    pub fn look(&self, f: &File, about_to_run: bool) -> Option<String> {
        let v = self.verdict(f, about_to_run);
        if v.word == "fine" || v.word == "unread" || self.s.lock().unwrap().allowed.contains(&v.sha) { return None; }
        let path = sys::path_of(f.as_raw_fd()).unwrap_or_default();
        let name = shown(&path);
        if v.word == "odd" {
            // Only matters if someone wants to run it.
            if !about_to_run { return None; }
            self.report(&v, f);
            return Some(format!("The defender isn’t sure about {name}, so it didn’t open. If you trust it, allow it in Settings, Firewall and defender."));
        }
        let why = why(&v, &name);
        // Taking a file out of an installed Windows program can break it, so a guess is only reported there.
        let guess_inside = v.word == "looks" && ["/.local/share/bmcplus/windows/", "/var/lib/bmcplus/space/windows/"].iter().any(|p| path.to_string_lossy().contains(p));
        if !guess_inside {
            match self.jail.take(f, json!({"what": v.what, "word": v.word, "score": v.score, "sha": v.sha})) {
                Ok(_) => {
                    self.note("aside", &format!("{name} was set aside"), &why);
                    self.tell();
                    return Some(format!("{why} It was set aside."));
                }
                Err(e) => eprintln!("can't set {} aside: {e}", path.display()),
            }
        }
        self.report(&v, f);
        Some(format!("{why} It didn’t open."))
    }
    fn report(&self, v: &Verdict, f: &File) {
        // Give a download the moment it needs to take its final name.
        std::thread::sleep(Duration::from_millis(200));
        let Some(path) = sys::path_of(f.as_raw_fd()) else { return };
        let name = shown(&path);
        let mut s = self.s.lock().unwrap();
        if let Some(x) = s.found.iter_mut().find(|x| x["sha"] == json!(v.sha)) {
            (x["path"], x["name"]) = (json!(path.to_string_lossy()), json!(name));
            self.save(&s);
            drop(s);
            return self.tell();
        }
        s.found.insert(0, json!({"sha": v.sha, "path": path.to_string_lossy(), "name": name, "word": v.word, "what": v.what, "score": v.score, "time": now()}));
        s.found.truncate(100);
        self.save(&s);
        drop(s);
        self.note("found", &format!("{name} needs a look"), "The defender found a file it doesn’t trust. You decide what happens to it.");
        self.tell();
    }
    pub fn may_run(&self, f: &File) -> bool { self.look(f, true).is_none() }

    fn scan(self: &Arc<Self>) {
        { let mut s = self.s.lock().unwrap(); if s.scan.is_some() { return; } s.scan = Some((0, 0)); }
        self.stop_scan.store(false, SeqCst);
        self.tell();
        let c = self.clone();
        std::thread::spawn(move || {
            let (mut done, mut found, mut told) = (0, 0, Instant::now());
            watch::walk(&c, &mut |f| {
                if c.on() && c.look(f, false).is_some() { found += 1; }
                done += 1;
                c.s.lock().unwrap().scan = Some((done, found));
                if told.elapsed() > Duration::from_secs(1) { told = Instant::now(); c.tell(); }
                c.on() && !c.stop_scan.load(SeqCst)
            });
            let mut s = c.s.lock().unwrap();
            s.scan = None;
            if c.on() && !c.stop_scan.load(SeqCst) { s.last_scan = now(); c.save(&s); }
            drop(s);
            c.tell();
        });
    }

    // ---- Scrambling programs

    pub fn pause(&self, h: Hit) {
        if self.s.lock().unwrap().paused.is_some() { return watch::control(h.group.as_deref(), h.pid, self.places.uid, Do::Pause); }
        watch::control(h.group.as_deref(), h.pid, self.places.uid, Do::Pause);
        let folder = h.files.first().and_then(|f| Path::new(f).parent()).and_then(|p| p.file_name()).unwrap_or_default().to_string_lossy().into_owned();
        self.set_paused(Some(json!({"group": h.group, "pid": h.pid, "name": h.name, "count": h.files.len(), "files": h.files, "folder": folder, "time": now()})));
        self.note("paused", &format!("{} was paused", h.name), &format!("It scrambled {} files in {folder} within a minute, the way ransomware does. Stop it, unless you are encrypting files yourself.", h.files.len()));
        self.tell();
    }
    fn set_paused(&self, v: Option<Value>) {
        let p = self.places.run.join("guard/paused.json");
        let _ = match &v { Some(v) => fs::write(p, v.to_string()), None => fs::remove_file(p) };
        self.s.lock().unwrap().paused = v;
    }

    // ---- Firewall

    fn fire(&self) {
        if !self.places.fire { return; }
        let r = {
            let s = self.s.lock().unwrap();
            let home: Vec<&str> = s.nets.iter().filter(|n| s.home.contains(&n.id) && !n.open).map(|n| n.device.as_str()).collect();
            fire::rules(s.firewall, s.strict, s.ssh, &home, &s.ports)
        };
        let ok = fire::load(&r).map_err(|e| eprintln!("the firewall rules didn't load: {e}")).is_ok();
        self.s.lock().unwrap().fire_ok = ok;
    }
    fn network(&self) {
        if !self.places.fire { return; }
        let nets = fire::networks();
        // "Sign in from another computer", in Settings under Developer tools. Its port follows the switch there.
        let ssh = Command::new("/usr/bin/systemctl").args(["is-active", "--quiet", "ssh.service", "ssh.socket"]).status().map_or(false, |s| s.success());
        let changed = { let mut s = self.s.lock().unwrap(); let c = s.nets != nets || s.ssh != ssh; (s.nets, s.ssh) = (nets, ssh); c };
        if changed { self.fire(); self.tell(); }
    }

    /// Every minute, and when something says so.
    fn tick(self: &Arc<Self>, last_try: &mut Option<Instant>) {
        self.network();
        // Where it is can change in the first seconds, when a stick's folders appear.
        let path = self.places.list();
        for w in [&self.quick, &self.slow] { w.lock().unwrap().use_list(&path.to_string_lossy()); }
        let list = List::open(&path).ok().and_then(|l| Some((l.len(), fs::metadata(&path).ok()?.mtime() as u64)));
        let state = Command::new("/usr/bin/systemctl").args(["is-active", LIST_JOB]).output().map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string()).unwrap_or_default();
        let getting = state == "activating" || state == "active";
        let (changed, fresh, online, due) = {
            let mut s = self.s.lock().unwrap();
            let changed = s.list != list || s.getting != getting;
            let fresh = s.list != list && list.is_some();
            (s.list, s.getting) = (list, getting);
            (changed, fresh, !s.nets.is_empty(), s.defender && now().saturating_sub(s.last_scan) > 7 * 86400)
        };
        if fresh {
            // What was fine yesterday may be on today's list.
            self.seen.lock().unwrap().clear();
            for w in [&self.quick, &self.slow] { w.lock().unwrap().stop(); }
            if due { self.scan(); }
        }
        if changed { self.tell(); }
        let old = list.map_or(true, |l| now().saturating_sub(l.1) > 20 * 3600);
        if old && online && !getting && !self.places.no_room() && self.on() && last_try.map_or(true, |t| t.elapsed() > Duration::from_secs(1800)) {
            *last_try = Some(Instant::now());
            let _ = Command::new("/usr/bin/systemctl").args(["start", "--no-block", LIST_JOB]).status();
        }
    }

    // ---- Requests

    /// Turning protection down takes the PIN or password, so a harmful program can't do it.
    fn person(&self, q: &Value) -> Result<(), Value> {
        let ask = |o: Value| -> Option<Value> {
            let mut s = UnixStream::connect(&self.places.lock).ok()?;
            s.set_read_timeout(Some(Duration::from_secs(30))).ok()?;
            s.write_all((o.to_string() + "\n").as_bytes()).ok()?;
            let mut l = String::new();
            BufReader::new(s.take(1 << 16)).read_line(&mut l).ok()?;
            serde_json::from_str(&l).ok()
        };
        let sorry = || no("The lock isn’t answering. Try again.");
        if ask(json!({"do": "state"})).ok_or_else(sorry)?["state"]["set"] == json!(false) { return Ok(()); }
        let Some(secret) = q["secret"].as_str().filter(|s| !s.is_empty()) else { return Err(json!({"need": true})) };
        let a = ask(json!({"do": "check", "secret": secret, "pin": q["pin"] == json!(true)})).ok_or_else(sorry)?;
        if a["open"] == json!(true) { Ok(()) } else { Err(no(a["problem"].as_str().unwrap_or("That isn’t right."))) }
    }

    fn handle(self: &Arc<Self>, q: &Value, file: Option<File>) -> Result<Value, Value> {
        let text = |k: &str| q[k].as_str().unwrap_or("").to_string();
        let value = q["value"].as_bool().unwrap_or(false);
        let changed = |fire: bool| { if fire { self.fire(); } self.tell(); Ok(yes()) };
        match q["do"].as_str().unwrap_or("") {
            "state" => return Ok(json!({"state": self.state(), "blocked": if self.places.fire { fire::blocked() } else { None }})),
            "network" => self.network(),
            "check" => {
                let f = file.ok_or_else(|| no("?"))?;
                let bad = if self.on() { self.look(&f, true) } else { None };
                return Ok(match bad { Some(why) => json!({"blocked": why}), None => yes() });
            }
            "defender" => {
                if !value { self.person(q)?; }
                { let mut s = self.s.lock().unwrap(); s.defender = value; self.on.store(value, SeqCst); self.save(&s); }
                return changed(false);
            }
            "firewall" => {
                if !value { self.person(q)?; }
                { let mut s = self.s.lock().unwrap(); s.firewall = value; self.save(&s); }
                return changed(true);
            }
            "strict" => {
                if !value { self.person(q)?; }
                { let mut s = self.s.lock().unwrap(); s.strict = value; self.save(&s); }
                return changed(true);
            }
            "port-add" => {
                let p = fire::port_from(q).ok_or_else(|| no("Use a port number from 1 to 65535."))?;
                if self.s.lock().unwrap().ports.iter().any(|x| (x.port, x.udp) == (p.port, p.udp)) { return Err(no("That port is already open.")); }
                self.person(q)?;
                { let mut s = self.s.lock().unwrap(); if s.ports.len() >= 50 { return Err(no("That’s the most ports there can be.")); } s.ports.push(p); self.save(&s); }
                return changed(true);
            }
            "port-remove" => {
                { let mut s = self.s.lock().unwrap(); s.ports.retain(|x| json!(x.port) != q["port"] || json!(x.udp) != q["udp"]); self.save(&s); }
                return changed(true);
            }
            "home" => {
                let id = text("id");
                {
                    let mut s = self.s.lock().unwrap();
                    let Some(n) = s.nets.iter().find(|n| n.id == id) else { return Err(no("That network isn’t connected any more.")) };
                    if value && n.open { return Err(no("This Wi-Fi has no password, so anyone nearby can join it. It can’t be a home network.")); }
                    s.asked.insert(id.clone());
                    if value { s.home.insert(id); } else { s.home.remove(&id); }
                    self.save(&s);
                }
                return changed(true);
            }
            "put-back" => {
                self.person(q)?;
                let (path, about) = self.jail.put_back(&text("id"), &self.places.home).map_err(|e| no(&format!("It couldn’t be put back: {e}.")))?;
                { let mut s = self.s.lock().unwrap(); if let Some(h) = about["sha"].as_str() { s.allowed.insert(h.into()); } self.save(&s); }
                self.tell();
                return Ok(json!({"ok": true, "path": path.to_string_lossy()}));
            }
            "delete" => { self.jail.drop_for_good(&text("id")).map_err(|_| no("It couldn’t be deleted."))?; return changed(false); }
            "allow" => {
                self.person(q)?;
                { let mut s = self.s.lock().unwrap(); let h = text("sha"); if !s.found.iter().any(|x| x["sha"] == json!(h)) { return Err(no("It isn’t there any more.")); } s.found.retain(|x| x["sha"] != json!(h)); s.allowed.insert(h); self.save(&s); }
                return changed(false);
            }
            "set-aside" => {
                let h = text("sha");
                let about = self.s.lock().unwrap().found.iter().find(|x| x["sha"] == json!(h)).cloned().ok_or_else(|| no("It isn’t there any more."))?;
                let gone = match sys::open(Path::new(about["path"].as_str().unwrap_or("")), libc::O_RDONLY | libc::O_NONBLOCK, 0) {
                    Err(e) if e.kind() == io::ErrorKind::NotFound => true,
                    Err(_) => false,
                    Ok(f) => self.jail.take(&f, json!({"what": about["what"], "word": about["word"], "score": about["score"], "sha": h})).is_ok(),
                };
                if !gone { return Err(no("It couldn’t be moved. Is its drive plugged in?")); }
                { let mut s = self.s.lock().unwrap(); s.found.retain(|x| x["sha"] != json!(h)); self.save(&s); }
                return changed(false);
            }
            "scan" => if value { self.scan() } else { self.stop_scan.store(true, SeqCst) },
            "end-paused" | "resume" => {
                let end = q["do"] == json!("end-paused");
                if !end { self.person(q)?; }
                let p = self.s.lock().unwrap().paused.clone().ok_or_else(|| no("It isn’t running any more."))?;
                watch::control(p["group"].as_str(), p["pid"].as_i64().unwrap_or(0) as i32, self.places.uid, if end { Do::End } else { Do::Resume });
                self.set_paused(None);
                return changed(false);
            }
            _ => return Err(no("?")),
        }
        Ok(yes())
    }

    fn talk(self: Arc<Self>, mut s: UnixStream) -> io::Result<()> {
        if !matches!(sys::peer(s.as_raw_fd()), Some(u) if u == 0 || u == self.places.uid) { return Ok(()); }
        s.set_read_timeout(Some(Duration::from_secs(5)))?;
        s.set_write_timeout(Some(Duration::from_millis(500)))?;
        let (mut text, mut file) = (vec![], None);
        while !text.contains(&b'\n') {
            let (t, f) = judge::receive(s.as_raw_fd(), 4096)?;
            if t.is_empty() || text.len() > 8192 { return Ok(()); }
            text.extend(t);
            file = f.map(File::from).or(file);
        }
        let q: Value = serde_json::from_slice(&text).unwrap_or(Value::Null);
        if q["do"] == json!("watch") {
            let mut w = self.watchers.lock().unwrap();
            if w.len() >= 8 { return Ok(()); }
            w.push(s);
            drop(w);
            self.tell();
            return Ok(());
        }
        let a = self.handle(&q, file).unwrap_or_else(|e| e);
        s.write_all((a.to_string() + "\n").as_bytes())
    }
}

/// A name without line breaks and other tricks, for messages.
fn shown(path: &Path) -> String { path.file_name().unwrap_or_default().to_string_lossy().chars().filter(|c| !c.is_control() && !('\u{202a}'..='\u{202e}').contains(c) && !('\u{2066}'..='\u{2069}').contains(c)).take(120).collect() }

/// Why a file was stopped, in one or two sentences a person understands.
fn why(v: &Verdict, name: &str) -> String {
    match (v.word.as_str(), v.what.as_str()) {
        ("known", "Test") => format!("{name} is the harmless test file for virus scanners, and the defender noticed it."),
        ("known", "Malware" | "") => format!("{name} is on the list of known harmful files."),
        ("known", w) => format!("{name} is on the list of known harmful files ({}).", w.to_lowercase()),
        _ => format!("{name} looks a lot like harmful programs the defender has learned from."),
    }
}

pub fn serve() -> io::Result<()> {
    let uid = |name: &str| -> io::Result<(u32, PathBuf)> {
        fs::read_to_string("/etc/passwd")?.lines().map(|l| l.split(':').collect::<Vec<_>>()).find(|f| f[0] == name && f.len() > 5).and_then(|f| Some((f[2].parse().ok()?, f[5].into()))).ok_or_else(|| io::Error::other(format!("there is no {name}")))
    };
    let (who, home) = uid("founder")?;
    let (worker, _) = uid("bmcjudge")?;
    let env = |k: &str, d: &str| PathBuf::from(std::env::var(k).unwrap_or_else(|_| d.into())); // only systemd and the tests can set these
    let p = Places {
        uid: who, worker, roots: vec![home.clone(), "/var/lib/bmcplus/space/windows".into()], media: vec!["/run/media/founder".into(), "/media/founder".into()], watched: vec![home.clone(), "/var/lib/bmcplus/space".into(), "/tmp".into(), "/var/tmp".into(), "/dev/shm".into()], home,
        dir: env("BMC_GUARD_DIR", "/var/lib/bmcplus/guard"), run: env("BMC_GUARD_RUN", "/run/bmcplus"), model: env("BMC_GUARD_MODEL", "/usr/share/bmcplus/guard/model.txt"), socket: env("BMC_GUARD_SOCKET", SOCKET),
        lock: env("BMC_LOCK_SOCKET", "/run/bmcplus/lock.sock"), fire: std::env::var("BMC_GUARD_FIREWALL").map_or(true, |v| v != "0"),
    };
    fs::create_dir_all(p.run.join("guard"))?;
    let socket = p.socket.clone();
    let core = Arc::new(Core::new(p));
    core.fire();

    let _ = fs::remove_file(&socket);
    let door = UnixListener::bind(&socket)?;
    std::os::unix::fs::chown(&socket, Some(who), Some(who))?;
    fs::set_permissions(&socket, fs::Permissions::from_mode(0o600))?;
    if let Err(e) = watch::start(&core) { eprintln!("can't watch files: {e}"); core.on.store(false, SeqCst); core.s.lock().unwrap().defender = false; }

    let c = core.clone();
    std::thread::spawn(move || { let mut last = None; loop { c.tick(&mut last); std::thread::sleep(Duration::from_secs(60)); } });
    let c = core.clone();
    std::thread::spawn(move || loop {
        // The checker's memory is only borrowed.
        std::thread::sleep(Duration::from_secs(10));
        for w in [&c.quick, &c.slow] { if let Ok(mut w) = w.try_lock() { w.rest(Duration::from_secs(30)); } }
    });
    let _ = Command::new("/usr/bin/systemd-notify").arg("--ready").status();
    for s in door.incoming().flatten() {
        if core.talking.load(SeqCst) >= 64 { continue; }
        core.talking.fetch_add(1, SeqCst);
        let c = core.clone();
        std::thread::spawn(move || { let n = c.clone(); let _ = c.talk(s); n.talking.fetch_sub(1, SeqCst); });
    }
    Ok(())
}

/// "bmc-guard check FILE". 0 is fine, 10 is blocked with a sentence, anything else means there was no answer.
pub fn check(path: &str) -> i32 {
    let ask = || -> io::Result<Value> {
        let f = File::open(path)?;
        let s = UnixStream::connect(std::env::var("BMC_GUARD_SOCKET").unwrap_or_else(|_| SOCKET.into()))?;
        s.set_read_timeout(Some(Duration::from_secs(40)))?;
        judge::send(s.as_raw_fd(), b"{\"do\":\"check\"}\n", Some(f.as_raw_fd()))?;
        let mut l = String::new();
        BufReader::new(s).read_line(&mut l)?;
        Ok(serde_json::from_str(&l)?)
    };
    match ask() {
        Ok(v) if v["blocked"].is_string() => { println!("{}", v["blocked"].as_str().unwrap()); 10 }
        Ok(v) if v["ok"] == json!(true) => 0,
        _ => 1,
    }
}
/// "bmc-guard ask JSON", for the network hook and for looking inside from a terminal.
pub fn ask(q: &str) -> io::Result<()> {
    let mut s = UnixStream::connect(std::env::var("BMC_GUARD_SOCKET").unwrap_or_else(|_| SOCKET.into()))?;
    s.write_all((q.to_string() + "\n").as_bytes())?;
    let mut l = String::new();
    BufReader::new(s).read_line(&mut l)?;
    print!("{l}");
    Ok(())
}
