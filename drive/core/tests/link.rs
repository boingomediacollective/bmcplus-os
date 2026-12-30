//! Both ends for real, over the real encrypted transport, on this computer.
use bmc_drive_core::{
    account::{Accounts, BmcPlus, Founder},
    client::{self, Drive, State, Token},
    host::{Host, Linked, Notice, Saved},
    link,
    net::Net,
    proto::{self, Answer, Ask, Event, Fault},
    random,
    store::Store,
};
use iroh::{EndpointId, SecretKey};
use std::{collections::HashMap, fs, future::Future, path::PathBuf, pin::Pin, sync::{Arc, Mutex}, time::Duration};
use tokio::{io::{AsyncReadExt, AsyncWriteExt}, sync::mpsc::UnboundedReceiver, time::timeout};

#[derive(Default)]
struct Pretend(Mutex<HashMap<String, Result<String, Fault>>>);
impl Accounts for Pretend {
    fn check<'a>(&'a self, t: &'a str) -> Pin<Box<dyn Future<Output = Result<Founder, Fault>> + Send + 'a>> {
        let r = self.0.lock().unwrap().get(t).cloned().unwrap_or(Err(Fault::SignIn));
        Box::pin(async move { r.map(|id| Founder { id, good_for: 900 }) })
    }
}

struct Pc {
    tmp: tempfile::TempDir,
    host: Host,
    hear: UnboundedReceiver<Notice>,
    saved: Saved,
    people: Arc<Pretend>,
    net: Net,
}
impl Pc {
    async fn new() -> Pc {
        let tmp = tempfile::tempdir().unwrap();
        let place = Store::create(tmp.path()).unwrap();
        let mut saved = Saved::fresh("Home drive");
        saved.drive = Store::identify(&place);
        saved.place = Some(place);
        let people = Arc::new(Pretend::default());
        for (t, id) in [("malakai-key", "malakai"), ("sam-key", "sam")] {
            people.0.lock().unwrap().insert(t.into(), Ok(id.into()));
        }
        people.0.lock().unwrap().insert("viewer-key".into(), Err(Fault::WrongAccount));
        let net = Net::Pretend(tmp.path().join("book"));
        let (host, hear) = Host::start(saved.clone(), net.clone(), people.clone()).await.unwrap();
        Pc { tmp, host, hear, saved, people, net }
    }
    /// The newest lists the window would have written down.
    fn lists(&mut self) -> &mut Saved {
        while let Ok(n) = self.hear.try_recv() {
            if let Notice::Save(l) = n {
                (self.saved.linked, self.saved.codes) = (l.linked, l.codes);
            }
        }
        &mut self.saved
    }
    async fn link(&self, person: &str) -> (SecretKey, EndpointId) {
        let code = self.host.make_code(person, false).unwrap();
        let key = SecretKey::from_bytes(&random());
        let (id, drive, who) = self.join(&key, &code).await.expect("links");
        assert_eq!((drive.as_str(), who.as_str(), id), ("Home drive", person, self.host.id()));
        (key, id)
    }
    async fn join(&self, key: &SecretKey, code: &str) -> Option<(EndpointId, String, String)> {
        for _ in 0..100 {
            // The meeting point takes a moment to open.
            let m = link::meeting(code).unwrap().key.public();
            if matches!(&self.net, Net::Pretend(b) if b.join(m.to_string()).exists()) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(50)).await;
        }
        client::link(&self.net, key.clone(), code, "Gateway").await.ok().flatten()
    }
    async fn open(&self, key: &SecretKey, id: EndpointId, token: &str) -> Drive {
        Drive::start(self.net.clone(), key.clone(), id, tok(token)).await.unwrap()
    }
    async fn on(&self, person: &str, token: &str) -> Drive {
        let (key, id) = self.link(person).await;
        let d = self.open(&key, id, token).await;
        assert!(matches!(settle(&d).await, State::On { person: p, .. } if p == person));
        d
    }
    fn files(&self) -> PathBuf {
        self.tmp.path().join("BMC+ Shared/Files")
    }
}
fn tok(t: &str) -> Token {
    let t = (!t.is_empty()).then(|| t.to_owned());
    Arc::new(move || {
        let t = t.clone();
        Box::pin(async move { t })
    })
}
async fn settle(d: &Drive) -> State {
    timeout(Duration::from_secs(20), d.changed_from(&State::Off)).await.unwrap_or(State::Off)
}
async fn save(d: &Drive, path: &str, data: &[u8], base: Option<String>) -> (String, bool, String) {
    let Answer::Stage(stage) = d.ask(Ask::Begin { path: path.into(), keep: false }).await.unwrap() else { panic!() };
    for (i, c) in data.chunks(proto::PIECE).enumerate() {
        d.ask_with(Ask::Write { stage: stage.clone(), offset: (i * proto::PIECE) as u64 }, c).await.unwrap();
    }
    match d.ask(Ask::Commit { stage, path: path.into(), base, changed: None }).await.unwrap() {
        Answer::Saved { path, entry, clash } => (path, clash, entry.version),
        a => panic!("{a:?}"),
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn link_sign_in_and_share() {
    let pc = Pc::new().await;
    let m = pc.on("Malakai", "malakai-key").await;
    let s = pc.on("Sam", "sam-key").await;
    let mut heard = s.events();
    let big: Vec<u8> = (0..(3 << 20) + 5).map(|i| (i * 7 % 251) as u8).collect();
    let (_, _, v) = save(&m, "cut.mov", &big, None).await;
    assert_eq!(fs::read(pc.files().join("cut.mov")).unwrap(), big);
    timeout(Duration::from_secs(5), async { while heard.recv().await.unwrap() != (Event::Changed { folder: "".into() }) {} }).await.unwrap();
    let (a, d) = s.ask_with(Ask::Read { path: "cut.mov".into(), version: v.clone(), offset: 3 << 20, len: 100 }, &[]).await.unwrap();
    assert_eq!((a, d.as_slice()), (Answer::Data, &big[3 << 20..]));
    save(&m, "cut.mov", b"M", Some(v.clone())).await;
    let (at, clash, _) = save(&s, "cut.mov", b"S", Some(v)).await;
    assert_eq!((at.as_str(), clash), ("cut (Sam’s version).mov", true));
    timeout(Duration::from_secs(5), async { while !matches!(heard.recv().await.unwrap(), Event::Clash { .. }) {} }).await.unwrap();
    // Changes made on the PC itself reach the laptops too.
    fs::create_dir(pc.files().join("From the PC")).unwrap();
    tokio::time::sleep(Duration::from_millis(700)).await;
    while heard.try_recv().is_ok() {}
    fs::write(pc.files().join("From the PC/x.txt"), "x").unwrap();
    timeout(Duration::from_secs(8), async { while heard.recv().await.unwrap() != (Event::Changed { folder: "From the PC".into() }) {} }).await.unwrap();
    for bad in ["../System/drive.json", "..", "/etc/passwd", "a/../../x"] {
        assert_eq!(m.ask(Ask::Stat { path: bad.into() }).await, Err(Fault::BadName));
        assert_eq!(m.ask(Ask::Begin { path: bad.into(), keep: true }).await, Err(Fault::BadName));
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn a_code_works_once_and_only_the_right_one() {
    let mut pc = Pc::new().await;
    let code = pc.host.make_code("Sam", false).unwrap();
    let (a, b) = (SecretKey::from_bytes(&random()), SecretKey::from_bytes(&random()));
    assert!(client::link(&pc.net, a.clone(), "not a code", "x").await.unwrap().is_none());
    assert!(pc.join(&a, &code).await.is_some());
    assert!(pc.join(&b, &code).await.is_none(), "used up");
    // Someone who saw the meeting point's address, but not the code.
    let code = pc.host.make_code("Sam", false).unwrap();
    let m = link::meeting(&code).unwrap().key.public();
    tokio::time::sleep(Duration::from_secs(2)).await;
    let ep = pc.net.endpoint(b, proto::DRIVE).await.unwrap();
    let c = ep.connect(pc.net.find(m), proto::LINK).await.unwrap();
    let (mut tx, mut rx) = c.open_bi().await.unwrap();
    proto::send(&mut tx, &proto::LinkAsk { proof: [0; 32], laptop: "x".into() }).await.unwrap();
    assert!(matches!(proto::receive::<proto::LinkAnswer>(&mut rx, 999).await.unwrap(), proto::LinkAnswer::No));
    assert_eq!(pc.lists().linked.len(), 1);
}

#[tokio::test(flavor = "multi_thread")]
async fn strangers_get_nothing() {
    let pc = Pc::new().await;
    let d = pc.open(&SecretKey::from_bytes(&random()), pc.host.id(), "malakai-key").await;
    assert_eq!(settle(&d).await, State::Unlinked);
    assert_eq!(d.ask(Ask::List { path: "".into() }).await, Err(Fault::SignIn));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_linked_laptop_still_has_to_sign_in() {
    let mut pc = Pc::new().await;
    let (key, id) = pc.link("Malakai").await;
    for (token, want) in [("", State::SignIn), ("made-up", State::SignIn), ("viewer-key", State::WrongAccount)] {
        let d = pc.open(&key, id, token).await;
        assert_eq!(settle(&d).await, want);
        assert!(d.ask(Ask::List { path: "".into() }).await.is_err());
        d.stop().await;
    }
    // Skipping the sign-in step and asking anyway.
    let ep = pc.net.endpoint(key.clone(), proto::DRIVE).await.unwrap();
    let c = ep.connect(pc.net.find(id), proto::DRIVE).await.unwrap();
    for ask in [Ask::List { path: "".into() }, Ask::Watch, Ask::MakeFolder { path: "x".into() }] {
        let (mut tx, mut rx) = c.open_bi().await.unwrap();
        proto::send(&mut tx, &proto::Request { id: 1, ask }).await.unwrap();
        assert_eq!(proto::receive::<Answer>(&mut rx, 999).await.unwrap(), Answer::Fault(Fault::SignIn));
    }
    ep.close().await;
    assert!(!pc.files().join("x").exists());
    // The first account used on it is the only one from then on.
    let d = pc.open(&key, id, "malakai-key").await;
    assert!(matches!(settle(&d).await, State::On { .. }));
    d.stop().await;
    assert_eq!(pc.lists().linked[0].account.as_deref(), Some("malakai"));
    let d = pc.open(&key, id, "sam-key").await;
    assert_eq!(settle(&d).await, State::WrongAccount);
}

#[tokio::test(flavor = "multi_thread")]
async fn unlinking_ends_it_at_once() {
    let pc = Pc::new().await;
    let d = pc.on("Sam", "sam-key").await;
    let on = d.state();
    let id: Vec<Linked> = { let mut pc = pc; let l = pc.lists().linked.clone(); pc.host.unlink(&l[0].id); std::mem::forget(pc); l };
    assert_eq!(id.len(), 1);
    assert_eq!(timeout(Duration::from_secs(5), d.changed_from(&on)).await.unwrap(), State::Unlinked);
    assert!(d.ask(Ask::List { path: "".into() }).await.is_err());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_test_usb_can_link_again_and_again() {
    let mut pc = Pc::new().await;
    let code = pc.host.make_code("Malakai", true).unwrap();
    for _ in 0..3 {
        assert!(pc.join(&SecretKey::from_bytes(&random()), &code).await.is_some());
    }
    assert_eq!(pc.lists().linked.len(), 1, "the newest takes the old one's place");
    let id = pc.lists().linked[0].id.clone();
    pc.host.unlink(&id);
    assert!(pc.join(&SecretKey::from_bytes(&random()), &code).await.is_none(), "unlinking ends its code too");
}

#[tokio::test(flavor = "multi_thread")]
async fn rides_out_a_restart_and_a_pulled_drive() {
    let mut pc = Pc::new().await;
    let d = pc.on("Malakai", "malakai-key").await;
    save(&d, "a.txt", b"x", None).await;
    let saved = pc.lists().clone();
    pc.host.stop().await;
    let ask = tokio::spawn({ let d = d.clone(); async move { d.ask(Ask::Stat { path: "a.txt".into() }).await } });
    tokio::time::sleep(Duration::from_secs(1)).await;
    let (host, _hear) = Host::start(saved, pc.net.clone(), pc.people.clone()).await.unwrap();
    assert!(matches!(ask.await.unwrap(), Ok(Answer::Entry(_))), "the app never noticed");
    // Pulled out, then back in. Windows won't move a folder in use; drive.yml pulls a real disk there.
    #[cfg(unix)]
    {
        let (place, away) = (pc.tmp.path().join("BMC+ Shared"), pc.tmp.path().join("away"));
        fs::rename(&place, &away).unwrap();
        tokio::time::sleep(Duration::from_secs(4)).await;
        assert_eq!(d.ask(Ask::Stat { path: "a.txt".into() }).await, Err(Fault::DriveGone));
        fs::rename(&away, &place).unwrap();
        tokio::time::sleep(Duration::from_secs(4)).await;
        assert!(d.ask(Ask::Stat { path: "a.txt".into() }).await.is_ok());
    }
    host.pause(true);
    tokio::time::sleep(Duration::from_millis(300)).await;
    host.pause(false);
    assert!(d.ask(Ask::Stat { path: "a.txt".into() }).await.is_ok());
}

/// The real check, against a pretend BMC+ on this computer.
#[tokio::test(flavor = "multi_thread")]
async fn asks_bmcplus_who_it_is() {
    let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let at = format!("http://127.0.0.1:{}", l.local_addr().unwrap().port());
    tokio::spawn(async move {
        loop {
            let (mut s, _) = l.accept().await.unwrap();
            let mut b = vec![0; 9000];
            let n = s.read(&mut b).await.unwrap();
            let q = String::from_utf8_lossy(&b[..n]).into_owned();
            let who = ["a.founder.k", "a.viewer.k"].iter().position(|k| q.contains(&format!("Bearer {k}\r\n")));
            let id = |i| format!("00000000-0000-0000-0000-00000000000{i}");
            let (code, body) = match who {
                None => (401, "{}".into()),
                Some(i) if q.starts_with("GET /auth/v1/user ") => (200, format!(r#"{{"id":"{}"}}"#, id(i))),
                Some(i) if q.contains(&format!("profiles?id=eq.{}&", id(i))) => (200, format!(r#"[{{"role":"{}"}}]"#, ["admin", "user"][i])),
                _ => (404, "{}".into()),
            };
            let _ = s.write_all(format!("HTTP/1.1 {code} x\r\ncontent-length: {}\r\nconnection: close\r\n\r\n{body}", body.len()).as_bytes()).await;
        }
    });
    let b = BmcPlus::new(&at).unwrap();
    assert_eq!(b.check("a.founder.k").await.unwrap().id, "00000000-0000-0000-0000-000000000000");
    assert_eq!(b.check("a.viewer.k").await, Err(Fault::WrongAccount));
    assert_eq!(b.check("a.fake.k").await, Err(Fault::SignIn));
    assert_eq!(b.check("a.b\r\nx: y.c").await, Err(Fault::SignIn));
    assert!(BmcPlus::new("https://example.com").is_err());
    assert!(BmcPlus::new("http://127.0.0.1:1@example.com").is_err());
}
