//! What this laptop knows about the drive: folder lists it has seen lately, which version of a file
//! was last opened here, and what is kept on the laptop.
use crate::kept::Kept;
use bmc_drive_core::{
    client::{Drive, State},
    names::Rel,
    proto::{Answer, Ask, Entry, Event, Fault, Version},
};
use std::{
    collections::HashMap,
    sync::{Arc, Mutex, MutexGuard, RwLock, atomic::{AtomicBool, Ordering::SeqCst}},
    time::{Duration, Instant},
};
use tokio::{sync::broadcast, time::timeout};

/// Looking around must never hold up the desktop. Reading and saving may wait out a drop.
const LOOK: Duration = Duration::from_secs(4);
const LIST_LIFE: Duration = Duration::from_secs(15);
const SEEN_LIFE: Duration = Duration::from_secs(24 * 60 * 60);

pub fn locked<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

type Listing = Arc<HashMap<String, Entry>>;
#[derive(Default)]
struct Lists {
    /// Moves on with every change, so a list that was already on its way isn't kept.
    turn: u64,
    all: HashMap<Rel, (Instant, Listing)>,
}

/// Things worth telling the person.
#[derive(Clone, Debug, PartialEq)]
pub enum Tell {
    Changed(String),
    State,
    Clash { path: String, copy: String, by: String },
    Unsaved(String),
    Trash,
    Kept,
    Projects,
}

pub struct Remote {
    drive: RwLock<Option<Drive>>,
    lists: Mutex<Lists>,
    seen: Mutex<HashMap<Rel, (Instant, Version)>>,
    room: Mutex<Option<(Instant, u64, u64)>>,
    pub people: Mutex<Vec<String>>,
    /// False while the PC is there but its drive isn't.
    plugged: AtomicBool,
    pub kept: Kept,
    pub tell: broadcast::Sender<Tell>,
}

impl Remote {
    pub fn new(kept: Kept) -> Arc<Self> {
        Arc::new(Remote {
            drive: RwLock::default(),
            lists: Mutex::default(),
            seen: Mutex::default(),
            room: Mutex::default(),
            people: Mutex::default(),
            plugged: true.into(),
            kept,
            tell: broadcast::channel(512).0,
        })
    }

    pub fn set(&self, d: Option<Drive>) -> Option<Drive> {
        self.forget_lists(None);
        std::mem::replace(&mut *self.drive.write().unwrap_or_else(|e| e.into_inner()), d)
    }
    pub fn drive(&self) -> Option<Drive> {
        self.drive.read().unwrap_or_else(|e| e.into_inner()).clone()
    }
    pub fn state(&self) -> Option<State> {
        self.drive().map(|d| d.state())
    }
    pub fn on(&self) -> bool {
        matches!(self.state(), Some(State::On { .. })) && self.plugged()
    }
    pub fn plugged(&self) -> bool {
        self.plugged.load(SeqCst)
    }

    /// Follow one drive until it is replaced.
    pub async fn follow(self: Arc<Self>, d: Drive) {
        let mut events = d.events();
        let mut was = d.state();
        loop {
            tokio::select! {
                now = d.changed_from(&was) => {
                    was = now;
                    self.forget_lists(None);
                    if !matches!(was, State::On { .. }) { locked(&self.people).clear(); self.plugged.store(true, SeqCst); }
                    let _ = self.tell.send(Tell::State);
                    let _ = self.tell.send(Tell::Changed(String::new()));
                }
                e = events.recv() => match e {
                    Ok(Event::Changed { folder }) => {
                        if let Ok(f) = Rel::parse(&folder) { self.forget_lists(Some(&f)); }
                        let _ = self.tell.send(Tell::Changed(folder));
                    }
                    Ok(Event::Clash { path, copy, by }) => { let _ = self.tell.send(Tell::Clash { path, copy, by }); }
                    Ok(Event::Here { people, plugged }) => {
                        *locked(&self.people) = people;
                        if self.plugged.swap(plugged, SeqCst) != plugged {
                            self.forget_lists(None);
                            let _ = self.tell.send(Tell::Changed(String::new()));
                        }
                        let _ = self.tell.send(Tell::State);
                    }
                    Ok(Event::Projects) => { let _ = self.tell.send(Tell::Projects); }
                    Ok(Event::TrashChanged) => { let _ = self.tell.send(Tell::Trash); }
                    Ok(Event::Anything) | Err(broadcast::error::RecvError::Lagged(_)) => {
                        self.forget_lists(None);
                        let _ = self.tell.send(Tell::Changed(String::new()));
                    }
                    Err(_) => return,
                },
            }
        }
    }

    /// For someone's work: waits out a longer drop.
    pub async fn save(&self, ask: Ask) -> Result<Answer, Fault> {
        self.ask_with(ask, &[]).await.map(|r| r.0)
    }
    /// For everything but the contents of files.
    pub async fn ask(&self, ask: Ask) -> Result<Answer, Fault> {
        let d = self.drive().ok_or(Fault::Off)?;
        if d.away_for().is_some_and(|t| t > LOOK) {
            return Err(Fault::Off);
        }
        // Commits and the like may take long on the PC; what is limited is waiting for a PC that's gone.
        let work = d.ask(ask);
        tokio::pin!(work);
        loop {
            tokio::select! {
                r = &mut work => return r,
                _ = tokio::time::sleep(Duration::from_millis(250)) => {
                    if d.away_for().is_some_and(|t| t > LOOK) { return Err(Fault::Off); }
                }
            }
        }
    }
    pub async fn ask_with(&self, ask: Ask, data: &[u8]) -> Result<(Answer, Vec<u8>), Fault> {
        let d = self.drive().ok_or(Fault::Off)?;
        d.ask_with(ask, data).await
    }

    pub fn forget_lists(&self, folder: Option<&Rel>) {
        let mut l = locked(&self.lists);
        l.turn += 1;
        match folder {
            Some(f) => {
                l.all.remove(f);
            }
            None => l.all.clear(),
        }
    }
    /// After a change made here, before the PC says so itself.
    pub fn touched(&self, p: &Rel) {
        let mut l = locked(&self.lists);
        l.turn += 1;
        l.all.retain(|f, _| *f != p.parent() && !f.starts_with(p));
    }

    pub async fn list(&self, p: &Rel) -> Result<Listing, Fault> {
        let turn = {
            let l = locked(&self.lists);
            if let Some((t, e)) = l.all.get(p) && t.elapsed() < LIST_LIFE {
                return Ok(e.clone());
            }
            l.turn
        };
        match timeout(5 * LOOK, self.ask(Ask::List { path: p.to_string() })).await.unwrap_or(Err(Fault::Failed)) {
            Ok(Answer::Entries(e)) => {
                let e: Listing = Arc::new(e.into_iter().filter(|e| bmc_drive_core::names::fine(&e.name)).map(|e| (e.name.clone(), e)).collect());
                let mut l = locked(&self.lists);
                if l.turn == turn {
                    if l.all.len() > 400 {
                        l.all.retain(|_, (t, _)| t.elapsed() < LIST_LIFE);
                    }
                    l.all.insert(p.clone(), (Instant::now(), e.clone()));
                }
                Ok(e)
            }
            Ok(_) => Err(Fault::Failed),
            // Off: show what is kept here.
            Err(f) if away(f) => match self.kept.list(p) {
                Some(l) => Ok(Arc::new(l)),
                None if p.is_root() => Ok(Arc::default()),
                None => Err(f),
            },
            Err(f) => Err(f),
        }
    }

    pub async fn find(&self, p: &Rel) -> Result<Entry, Fault> {
        self.list(&p.parent()).await?.get(p.name()).cloned().ok_or(Fault::NotFound)
    }

    /// The version last opened or saved here: what a save from here is based on.
    pub fn seen(&self, p: &Rel) -> Option<Version> {
        locked(&self.seen).get(p).filter(|(t, _)| t.elapsed() < SEEN_LIFE).map(|(_, v)| v.clone())
    }
    pub fn saw(&self, p: &Rel, v: &str) {
        let mut s = locked(&self.seen);
        if s.len() > 5000 {
            s.retain(|_, (t, _)| t.elapsed() < SEEN_LIFE / 24);
        }
        s.insert(p.clone(), (Instant::now(), v.to_owned()));
    }
    pub fn unsee(&self, p: &Rel) {
        locked(&self.seen).retain(|k, _| !k.starts_with(p));
    }

    /// Never waits: the desktop asks for this while drawing.
    pub fn room(self: &Arc<Self>) -> (u64, u64) {
        let known = *locked(&self.room);
        if known.is_none_or(|(t, ..)| t.elapsed() > Duration::from_secs(15)) && self.on() {
            *locked(&self.room) = Some((Instant::now(), known.map_or(0, |k| k.1), known.map_or(0, |k| k.2)));
            let me = self.clone();
            tokio::spawn(async move {
                if let Ok(Answer::Room { total, free }) = me.ask(Ask::Room).await {
                    *locked(&me.room) = Some((Instant::now(), total, free));
                    let _ = me.tell.send(Tell::State);
                }
            });
        }
        known.map_or((0, 0), |(_, t, f)| (t, f))
    }
}

/// The drive can't be used right now, as opposed to a problem with this one file.
pub fn away(f: Fault) -> bool {
    matches!(f, Fault::Off | Fault::DriveGone | Fault::SignIn | Fault::WrongAccount)
}
