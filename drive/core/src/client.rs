//! The laptop's side: keeps one connection to the PC, comes back after drops, and gives up fast
//! once the PC is really gone, so no app hangs on it.
use crate::{
    host, link,
    net::Net,
    proto::{self, Answer, Ask, BIGGEST_ANSWER, Event, Fault, LinkAnswer, LinkAsk, PIECE, Request},
    random,
};
use anyhow::{Context, Result, bail};
use iroh::{
    Endpoint, EndpointId, SecretKey,
    endpoint::{Connection, ConnectionError},
};
use std::{
    future::Future,
    pin::Pin,
    sync::Arc,
    time::{Duration, Instant},
};
use tokio::{
    io::AsyncReadExt,
    sync::{Notify, broadcast, watch},
    time::timeout,
};

/// How long a drop may last before calls start failing.
const GRACE: Duration = Duration::from_secs(30);
/// The PC trusts a sign-in for 15 minutes, so show it again well before.
const HELLO_AGAIN: Duration = Duration::from_secs(8 * 60);

/// Gives a fresh BMC+ key, or none when nobody is signed in.
pub type Token = Arc<dyn Fn() -> Pin<Box<dyn Future<Output = Option<String>> + Send>> + Send + Sync>;

#[derive(Clone, Debug, PartialEq)]
pub enum State {
    /// Looking for the PC. It may simply be off.
    Off,
    SignIn,
    WrongAccount,
    /// The PC no longer knows this laptop.
    Unlinked,
    On { drive: String, person: String },
}

struct Now {
    state: State,
    conn: Option<Connection>,
}

struct Inner {
    net: Net,
    host: EndpointId,
    endpoint: Endpoint,
    token: Token,
    now: watch::Sender<Now>,
    last_on: std::sync::Mutex<Option<Instant>>,
    events: broadcast::Sender<Event>,
    hurry: Notify,
}

#[derive(Clone)]
pub struct Drive(Arc<Inner>);

/// Uses a code from the PC. Returns the PC's identity, the drive's name and whose laptop this is.
pub async fn link(net: &Net, key: SecretKey, code: &str, laptop: &str) -> Result<Option<(EndpointId, String, String)>> {
    let Some(code) = link::read_code(code) else { return Ok(None) };
    let m = tokio::task::spawn_blocking(move || link::meeting(&code)).await??;
    let ep = net.endpoint(key, proto::DRIVE).await?;
    let r = timeout(Duration::from_secs(40), async {
        let conn = ep.connect(net.find(m.key.public()), proto::LINK).await?;
        let (mut tx, mut rx) = conn.open_bi().await?;
        proto::send(&mut tx, &LinkAsk { proof: m.prove(&ep.id(), laptop), laptop: laptop.into() }).await?;
        tx.finish()?;
        let a: LinkAnswer = proto::receive(&mut rx, 4096).await?;
        conn.close(0u32.into(), b"thanks");
        anyhow::Ok(a)
    })
    .await;
    ep.close().await;
    match r.context("nobody answered")?? {
        LinkAnswer::Linked { host, drive, person } => Ok(Some((EndpointId::from_bytes(&host)?, drive, person))),
        LinkAnswer::No => Ok(None),
    }
}

impl Drive {
    pub async fn start(net: Net, key: SecretKey, host: EndpointId, token: Token) -> Result<Self> {
        let endpoint = net.endpoint(key, proto::DRIVE).await?;
        let d = Drive(Arc::new(Inner {
            net,
            host,
            endpoint,
            token,
            now: watch::channel(Now { state: State::Off, conn: None }).0,
            last_on: Default::default(),
            events: broadcast::channel(512).0,
            hurry: Notify::new(),
        }));
        tokio::spawn(d.clone().keep_connected());
        Ok(d)
    }

    pub async fn stop(&self) {
        self.0.endpoint.close().await;
    }
    pub fn state(&self) -> State {
        self.0.now.borrow().state.clone()
    }
    pub fn events(&self) -> broadcast::Receiver<Event> {
        self.0.events.subscribe()
    }
    /// Returns once the state is no longer `from`.
    pub async fn changed_from(&self, from: &State) -> State {
        let mut w = self.0.now.subscribe();
        match w.wait_for(|n| n.state != *from).await {
            Ok(n) => n.state.clone(),
            Err(_) => State::Off,
        }
    }
    /// Try now instead of waiting: someone signed in, the network came back, a folder was opened.
    pub fn hurry(&self) {
        self.0.hurry.notify_waiters();
    }
    /// How long the PC has been out of reach, or nothing while it's there.
    pub fn away_for(&self) -> Option<Duration> {
        if matches!(self.state(), State::On { .. }) {
            return None;
        }
        Some(self.0.last_on.lock().unwrap().map_or(Duration::MAX, |t| t.elapsed()))
    }
    /// Is the traffic going straight to the PC, not through a relay?
    pub fn direct(&self) -> bool {
        self.0.now.borrow().conn.as_ref().is_some_and(|c| c.paths().iter().any(|p| p.is_selected() && p.is_ip()))
    }

    fn set(&self, state: State, conn: Option<Connection>) {
        self.0.now.send_replace(Now { state, conn });
    }

    async fn keep_connected(self) {
        let mut wait = Duration::from_secs(1);
        while !self.0.endpoint.is_closed() {
            let state = match self.visit().await {
                Ok(s) => s,
                Err(e) => {
                    log::info!("the PC isn't reachable: {e:#}");
                    State::Off
                }
            };
            if matches!(self.state(), State::On { .. }) {
                *self.0.last_on.lock().unwrap() = Some(Instant::now());
                wait = Duration::from_millis(500);
            }
            self.set(state, None);
            tokio::select! {
                _ = tokio::time::sleep(wait) => {}
                _ = self.0.hurry.notified() => {}
            }
            wait = (wait * 2).min(Duration::from_secs(20));
        }
    }

    /// One connection, from finding the PC to losing it. Returns why it ended.
    async fn visit(&self) -> Result<State> {
        let Some(token) = (self.0.token)().await else { return Ok(State::SignIn) };
        let conn = timeout(Duration::from_secs(25), self.0.endpoint.connect(self.0.net.find(self.0.host), proto::DRIVE)).await.context("no answer")??;
        let (drive, person) = match hello(&conn, token).await {
            Ok(Answer::Welcome { drive, person }) => (drive, person),
            Ok(Answer::Fault(Fault::SignIn)) => return Ok(State::SignIn),
            Ok(Answer::Fault(Fault::WrongAccount)) => return Ok(State::WrongAccount),
            Ok(_) => return Ok(State::Off),
            Err(e) => return refused(&conn).map(Ok).unwrap_or(Err(e)),
        };
        self.set(State::On { drive, person }, Some(conn.clone()));
        // Whatever changed while away is unknown.
        let _ = self.0.events.send(Event::Anything);
        let hear = async {
            let (mut tx, mut rx) = conn.open_bi().await?;
            proto::send(&mut tx, &Request { id: 0, ask: Ask::Watch }).await?;
            loop {
                let e: Event = proto::receive(&mut rx, 1 << 20).await?;
                let _ = self.0.events.send(e);
            }
            #[allow(unreachable_code)]
            anyhow::Ok(())
        };
        let renew = async {
            loop {
                tokio::time::sleep(HELLO_AGAIN).await;
                let Some(token) = (self.0.token)().await else { return State::SignIn };
                match hello(&conn, token).await {
                    Ok(Answer::Welcome { .. }) => {}
                    Ok(Answer::Fault(Fault::WrongAccount)) => return State::WrongAccount,
                    Ok(Answer::Fault(Fault::SignIn)) => return State::SignIn,
                    _ => return State::Off,
                }
            }
        };
        let end = tokio::select! {
            _ = hear => State::Off,
            s = renew => s,
            _ = conn.closed() => State::Off,
        };
        let end = refused(&conn).unwrap_or(end);
        conn.close(0u32.into(), b"");
        Ok(end)
    }

    async fn conn(&self, until: Option<Instant>) -> Result<Connection, Fault> {
        let mut w = self.0.now.subscribe();
        let now = |n: &Now| match (&n.state, &n.conn) {
            (State::On { .. }, Some(c)) if c.close_reason().is_none() => Some(Ok(c.clone())),
            (State::On { .. } | State::Off, _) => None,
            (State::WrongAccount, _) => Some(Err(Fault::WrongAccount)),
            _ => Some(Err(Fault::SignIn)),
        };
        if let Some(r) = now(&w.borrow()) {
            return r;
        }
        let dropped = matches!(w.borrow().state, State::On { .. }).then(|| Instant::now() + GRACE);
        let until = until.or(dropped).or_else(|| self.0.last_on.lock().unwrap().map(|t| t + GRACE)).unwrap_or_else(Instant::now);
        let left = until.saturating_duration_since(Instant::now());
        let r = timeout(left, async {
            loop {
                if w.changed().await.is_err() {
                    return Err(Fault::Off);
                }
                if let Some(r) = now(&w.borrow_and_update()) {
                    return r;
                }
            }
        });
        r.await.unwrap_or(Err(Fault::Off))
    }

    pub async fn ask(&self, ask: Ask) -> Result<Answer, Fault> {
        self.ask_with(ask, &[]).await.map(|r| r.0)
    }

    /// Asks again after a drop. The same number goes with it, so a change still happens once.
    pub async fn ask_with(&self, ask: Ask, data: &[u8]) -> Result<(Answer, Vec<u8>), Fault> {
        let req = Request { id: u64::from_le_bytes(random()), ask };
        let mut until = None;
        loop {
            let conn = self.conn(until).await?;
            // Copying a big file on the PC before editing it, or moving one to the trash, takes a while.
            let most = Duration::from_secs(if req.ask.changes() { 30 * 60 } else { 60 });
            match timeout(most, exchange(&conn, &req, data)).await.unwrap_or_else(|_| Err(anyhow::anyhow!("no answer"))) {
                Ok((Answer::Fault(f), _)) => return Err(f),
                Ok(r) => return Ok(r),
                Err(e) => {
                    log::debug!("asking again: {e:#}");
                    if conn.close_reason().is_none() {
                        // The line is fine but this answer made no sense. Asking again won't help.
                        return Err(Fault::Failed);
                    }
                    until.get_or_insert_with(|| Instant::now() + GRACE);
                    tokio::time::sleep(Duration::from_millis(100)).await;
                }
            }
        }
    }
}

fn refused(c: &Connection) -> Option<State> {
    match c.close_reason() {
        Some(ConnectionError::ApplicationClosed(a)) if a.error_code == host::NOT_LINKED.into() => Some(State::Unlinked),
        _ => None,
    }
}

async fn hello(c: &Connection, token: String) -> Result<Answer> {
    let r = timeout(Duration::from_secs(40), exchange(c, &Request { id: 0, ask: Ask::Hello { token } }, &[])).await??;
    Ok(r.0)
}

async fn exchange(c: &Connection, req: &Request, data: &[u8]) -> Result<(Answer, Vec<u8>)> {
    let (mut tx, mut rx) = c.open_bi().await?;
    proto::send(&mut tx, req).await?;
    // The PC may answer (with a problem) without taking the data.
    let _ = tx.write_all(data).await;
    let _ = tx.finish();
    let a: Answer = proto::receive(&mut rx, BIGGEST_ANSWER).await?;
    let mut bytes = Vec::new();
    if a == Answer::Data {
        rx.take(PIECE as u64 + 1).read_to_end(&mut bytes).await?;
        if bytes.len() > PIECE {
            bail!("too much data");
        }
    }
    Ok((a, bytes))
}
