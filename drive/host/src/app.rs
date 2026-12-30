//! What the window does. Runs on one thread; the window, the worker and the clock send it messages,
//! and it answers with a fresh picture of everything for the window to draw.
use crate::{
    platform,
    worker::{Order, Report, Start},
};
use anyhow::{Context, Result, bail};
use bmc_drive_core::{
    backup,
    host::{Backup, Notice, Saved},
    names::plain_person,
    now_ms,
    store::Store,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    fs, io,
    io::{BufRead, BufReader, Write},
    path::{Path, PathBuf},
    sync::mpsc::{Receiver, Sender},
    time::{Duration, Instant},
};

#[derive(Serialize, Deserialize)]
struct File {
    saved: Saved,
    #[serde(default = "yes")]
    awake: bool,
    #[serde(default)]
    paused: bool,
}
fn yes() -> bool {
    true
}

pub enum Msg {
    /// Something was clicked.
    Ui(String),
    Worker(u64, Box<Report>),
    Gone(u64),
    Tick,
}

#[derive(Deserialize, Debug)]
#[serde(tag = "do", rename_all = "snake_case")]
enum Click {
    Hello,
    /// Share a folder on this drive.
    Share { drive: String },
    /// The same, on a new drive that gets everything from the backup first.
    ShareFromBackup { drive: String, backup: String },
    Backup { drive: String },
    BackupOff,
    Code { person: String, lasting: bool },
    DropCode { code: String },
    Unlink { id: String },
    Pause { on: bool },
    EmptyTrash,
    Awake { on: bool },
    AtStart { on: bool },
    OpenFolder,
    Fine,
    Quit,
}

pub struct App {
    file: PathBuf,
    all: File,
    send: Sender<Msg>,
    show: Box<dyn Fn(&Value) + Send>,
    worker: Option<platform::Running>,
    turn: u64,
    started: Instant,
    falls: u32,
    again: Option<Instant>,
    here: bool,
    people: Vec<String>,
    copy: Option<Backup>,
    code: Option<String>,
    problem: Option<String>,
    drives: Vec<platform::Disk>,
    net: String,
    api: String,
}

impl App {
    pub fn new(at: &Path, send: Sender<Msg>, show: impl Fn(&Value) + Send + 'static) -> Result<Self> {
        fs::create_dir_all(at)?;
        let file = at.join("share.json");
        let all = match fs::read(&file) {
            Ok(b) => serde_json::from_slice(&b).context("BMC+ Share’s own settings can’t be read")?,
            Err(e) if e.kind() == io::ErrorKind::NotFound => File { saved: Saved::fresh("Home drive"), awake: true, paused: false },
            Err(e) => return Err(e.into()),
        };
        let test = |k: &str| if cfg!(feature = "pretend") { std::env::var(k).unwrap_or_default() } else { String::new() };
        let mut a = App {
            file,
            all,
            send,
            show: Box::new(show),
            worker: None,
            turn: 0,
            started: Instant::now(),
            falls: 0,
            again: None,
            here: false,
            people: vec![],
            copy: None,
            code: None,
            problem: None,
            drives: vec![],
            net: test("BMC_DRIVE_NET"),
            api: test("BMC_API"),
        };
        a.save()?;
        a.look();
        a.restart();
        Ok(a)
    }

    pub fn run(mut self, hear: Receiver<Msg>) {
        self.draw();
        for m in hear {
            let quit = match m {
                Msg::Ui(s) => match serde_json::from_str(&s) {
                    Ok(Click::Quit) => true,
                    Ok(c) => {
                        if let Err(e) = self.click(c) {
                            self.problem = Some(format!("{e:#}"));
                        }
                        false
                    }
                    Err(e) => {
                        log::warn!("click: {e}");
                        continue;
                    }
                },
                Msg::Worker(t, r) if t == self.turn => {
                    self.heard(*r);
                    false
                }
                Msg::Gone(t) if t == self.turn && self.worker.is_some() => {
                    // Once in a while is bad luck. Again and again needs time in between.
                    self.falls = if self.started.elapsed() > Duration::from_secs(300) { 0 } else { self.falls + 1 };
                    self.stop();
                    self.again = Some(Instant::now() + Duration::from_secs(1 << self.falls.min(6)));
                    if self.falls > 2 {
                        self.problem = Some("Sharing keeps stopping. Check the internet connection and the drive. It keeps trying by itself.".into());
                    }
                    false
                }
                Msg::Tick => {
                    if !self.tick() {
                        continue;
                    }
                    false
                }
                _ => continue,
            };
            if quit {
                self.stop();
                platform::awake(false);
                return;
            }
            self.draw();
        }
    }

    fn save(&self) -> Result<()> {
        let new = self.file.with_extension("new");
        fs::write(&new, serde_json::to_vec_pretty(&self.all)?)?;
        fs::rename(&new, &self.file).context("saving")
    }

    fn stop(&mut self) {
        self.turn += 1;
        self.worker = None;
        self.here = false;
        self.people.clear();
        self.copy = None;
        self.code = None;
    }

    fn restart(&mut self) {
        self.stop();
        self.again = None;
        if self.all.saved.place.is_none() {
            return;
        }
        self.started = Instant::now();
        if let Err(e) = self.start() {
            log::error!("worker: {e:#}");
            self.falls += 1;
            self.again = Some(Instant::now() + Duration::from_secs(5 << self.falls.min(5)));
            self.problem = Some(format!("Sharing couldn’t start: {e:#}"));
        }
    }

    fn start(&mut self) -> Result<()> {
        let folders: Vec<&Path> = self.all.saved.place.iter().chain(self.all.saved.backup.iter().map(|b| &b.0)).map(|p| p.as_path()).filter(|p| p.exists()).collect();
        let (mut w, from) = platform::start(&folders)?;
        let first = Start { saved: self.all.saved.clone(), net: self.net.clone(), paused: self.all.paused, api: self.api.clone() };
        writeln!(w.to, "{}", serde_json::to_string(&first)?)?;
        self.worker = Some(w);
        let (send, turn) = (self.send.clone(), self.turn);
        std::thread::spawn(move || {
            for l in BufReader::new(from).lines() {
                let Ok(l) = l else { break };
                match serde_json::from_str(&l) {
                    Ok(r) => {
                        if send.send(Msg::Worker(turn, Box::new(r))).is_err() {
                            return;
                        }
                    }
                    Err(e) => log::warn!("worker said something odd: {e}"),
                }
            }
            let _ = send.send(Msg::Gone(turn));
        });
        Ok(())
    }

    fn order(&mut self, o: &Order) -> Result<()> {
        let w = self.worker.as_mut().context("Sharing isn’t running yet. Try again in a moment.")?;
        writeln!(w.to, "{}", serde_json::to_string(o)?).context("Sharing stopped. Try again in a moment.")
    }

    fn heard(&mut self, r: Report) {
        match r {
            Report::Ready => {}
            Report::Code(c) => self.code = Some(c),
            Report::Problem(p) => self.problem = Some(p),
            Report::Notice(n) => match n {
                Notice::Save(l) => {
                    // The worker faces the internet, so it only gets to say what it needs to.
                    self.all.saved.linked = l.linked;
                    self.all.saved.codes = l.codes;
                    if self.code.as_ref().is_some_and(|c| !self.all.saved.codes.iter().any(|x| x.code == *c)) {
                        self.code = None;
                    }
                    if let Err(e) = self.save() {
                        self.problem = Some(format!("{e:#}"));
                    }
                }
                Notice::Here(p) => self.people = p,
                Notice::Drive(on) => self.here = on,
                Notice::Linked { .. } => {}
                Notice::Backup(b) => self.copy = Some(b),
            },
        }
    }

    /// Is anything different? Drives come and go, and can come back under another letter.
    fn tick(&mut self) -> bool {
        let before = self.drives.clone();
        self.look();
        let mut moved = false;
        if let (Some(place), Some(id)) = (&self.all.saved.place, &self.all.saved.drive)
            && Store::identify(place).as_ref() != Some(id)
            && let Some(p) = self.drives.iter().map(|d| Path::new(&d.path).join(bmc_drive_core::store::FOLDER)).find(|p| Store::identify(p).as_ref() == Some(id))
        {
            self.all.saved.place = Some(p);
            moved = true;
        }
        if let Some((place, id)) = &self.all.saved.backup
            && backup::read(place).is_none_or(|m| m.id != *id)
            && let Some(p) = self.drives.iter().map(|d| Path::new(&d.path).join(backup::FOLDER)).find(|p| backup::read(p).is_some_and(|m| m.id == *id))
        {
            self.all.saved.backup = Some((p, id.clone()));
            moved = true;
        }
        if moved {
            let _ = self.save();
            self.restart();
        } else if self.again.is_some_and(|t| t <= Instant::now()) {
            self.restart();
        }
        platform::awake(self.all.awake && self.worker.is_some() && !self.all.paused);
        moved || self.drives != before || self.worker.is_some()
    }

    fn look(&mut self) {
        self.drives = platform::disks();
    }

    fn disk(&self, path: &str) -> Result<PathBuf> {
        self.drives.iter().find(|d| d.path == path).map(|d| PathBuf::from(&d.path)).context("That drive isn’t plugged in anymore.")
    }

    fn click(&mut self, c: Click) -> Result<()> {
        if !matches!(c, Click::Hello) {
            self.problem = None;
        }
        match c {
            Click::Hello | Click::Fine | Click::Quit => {}
            Click::Share { drive } => {
                let d = self.disk(&drive)?;
                let place = Store::create(&d).context("The folder couldn’t be made on that drive")?;
                self.take(place)?;
            }
            Click::ShareFromBackup { drive, backup } => {
                let (d, b) = (self.disk(&drive)?, self.disk(&backup)?.join(backup::FOLDER));
                if d.join(bmc_drive_core::store::FOLDER).exists() {
                    bail!("That drive already has a shared folder on it.");
                }
                let m = backup::read(&b).context("There’s no BMC+ backup on that drive.")?;
                let place = backup::fill_later(&d, &b).context("The folder couldn’t be made on that drive")?;
                self.all.saved.backup = Some((b, m.id));
                self.take(place)?;
            }
            Click::Backup { drive } => {
                let d = self.disk(&drive)?;
                let place = self.all.saved.place.as_ref().context("Choose the shared drive first.")?;
                if place.starts_with(&d) {
                    bail!("That’s the shared drive itself. A backup needs another one.");
                }
                let of = self.all.saved.drive.clone().unwrap_or_default();
                let b = backup::create(&d, &of).map_err(|e| {
                    if e.kind() == io::ErrorKind::AlreadyExists { anyhow::anyhow!("That drive already holds the backup of a different shared drive.") } else { anyhow::anyhow!("The backup folder couldn’t be made: {e}") }
                })?;
                let id = backup::read(&b).context("The backup folder can’t be read.")?.id;
                self.all.saved.backup = Some((b, id));
                self.save()?;
                self.restart();
            }
            Click::BackupOff => {
                self.all.saved.backup = None;
                self.save()?;
                self.restart();
            }
            Click::Code { person, lasting } => {
                let person = person.trim();
                if person.is_empty() {
                    bail!("Type whose laptop it is first.");
                }
                self.order(&Order::MakeCode { person: plain_person(person), lasting })?;
            }
            Click::DropCode { code } => {
                self.code = None;
                self.order(&Order::DropCode { code })?;
            }
            Click::Unlink { id } => {
                if self.worker.is_some() {
                    self.order(&Order::Unlink { id })?;
                } else {
                    // Must also work while sharing can't start.
                    self.all.saved.linked.retain(|l| l.id != id);
                    self.save()?;
                }
            }
            Click::Pause { on } => {
                self.all.paused = on;
                self.save()?;
                if on {
                    self.people.clear();
                }
                if self.worker.is_some() {
                    self.order(&Order::Pause { on })?;
                }
            }
            Click::EmptyTrash => self.order(&Order::EmptyTrash)?,
            Click::Awake { on } => {
                self.all.awake = on;
                self.save()?;
            }
            Click::AtStart { on } => platform::at_start(Some(on)).map(|_| ())?,
            Click::OpenFolder => {
                if let Some(p) = &self.all.saved.place {
                    platform::open(&p.join("Files"))?;
                }
            }
        }
        Ok(())
    }

    /// Share this folder from now on.
    fn take(&mut self, place: PathBuf) -> Result<()> {
        let id = Store::identify(&place).context("The folder can’t be read back.")?;
        if self.all.saved.backup.as_ref().is_some_and(|b| backup::read(&b.0).is_none_or(|m| m.of != id)) {
            self.all.saved.backup = None; // it belongs to the drive used before
        }
        self.all.saved.drive = Some(id);
        self.all.saved.place = Some(place);
        self.all.paused = false;
        self.save()?;
        self.falls = 0;
        self.restart();
        Ok(())
    }

    fn draw(&self) {
        let s = &self.all.saved;
        let letter = |p: &Path| self.drives.iter().find(|d| p.starts_with(&d.path)).map(|d| json!({"name": d.name, "path": d.path, "total": d.total, "free": d.free}));
        let state = match (&s.place, &self.worker) {
            (None, _) => "new",
            _ if self.all.paused => "paused",
            (_, None) => "stopped",
            _ if matches!(self.copy, Some(Backup::Filling)) => "filling",
            _ if self.here => "on",
            _ => "unplugged",
        };
        let (copy, when) = match self.copy {
            None => ("wait", 0),
            Some(Backup::Away) => ("away", 0),
            Some(Backup::Copying | Backup::Filling) => ("copying", 0),
            Some(Backup::Done(t)) => ("done", t),
            Some(Backup::Full) => ("full", 0),
            Some(Backup::Trouble) => ("trouble", 0),
        };
        (self.show)(&json!({
            "state": state, "now": now_ms(), "problem": self.problem, "people": self.people, "drives": self.drives,
            "drive": s.place.as_deref().and_then(letter),
            "laptops": s.linked.iter().map(|l| json!({"id": l.id, "laptop": l.laptop, "person": l.person, "seen": l.seen, "lasting": l.code.is_some()})).collect::<Vec<_>>(),
            "code": self.code.as_ref().and_then(|c| s.codes.iter().find(|x| x.code == *c)),
            "codes": s.codes.iter().filter(|c| c.lasting).collect::<Vec<_>>(),
            "backup": s.backup.as_ref().map(|b| json!({"state": copy, "when": when, "drive": letter(&b.0)})),
            "awake": self.all.awake, "atStart": platform::at_start(None).unwrap_or(false), "version": env!("CARGO_PKG_VERSION"),
        }));
    }
}
