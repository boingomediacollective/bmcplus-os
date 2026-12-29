//! bmc-drive: the laptop's side of the shared drive. Shows it as ~/Shared.
mod desk;
mod file;
mod fs;
mod kept;
mod remote;

use anyhow::{Context, Result};
use bmc_drive_core::{
    client::{self, Drive, Token},
    hex,
    net::Net,
    random,
};
use iroh::{EndpointId, SecretKey};
use remote::{Remote, locked};
use serde::{Deserialize, Serialize};
use std::{
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use tokio::sync::{Notify, broadcast};

#[derive(Clone, Serialize, Deserialize)]
pub struct Link {
    key: String,
    host: String,
    pub drive: String,
    pub person: String,
}

/// The BMC+ key, fetched from the desktop only when it is needed. Never written down.
pub struct Tokens {
    now: Mutex<Option<(Instant, String)>>,
    came: Notify,
    want: broadcast::Sender<()>,
}
impl Tokens {
    pub fn put(&self, t: String) {
        *locked(&self.now) = Some((Instant::now(), t));
        self.came.notify_waiters();
    }
    async fn get(&self) -> Option<String> {
        let came = self.came.notified();
        tokio::pin!(came);
        came.as_mut().enable();
        let fresh = |s: &Self| locked(&s.now).clone().filter(|(t, _)| t.elapsed() < Duration::from_secs(20)).map(|(_, t)| t);
        let t = match fresh(self) {
            Some(t) => t,
            None => {
                let _ = self.want.send(());
                let _ = tokio::time::timeout(Duration::from_secs(20), came).await;
                fresh(self)?
            }
        };
        (!t.is_empty()).then_some(t)
    }
}

pub struct App {
    pub remote: Arc<Remote>,
    pub token: Arc<Tokens>,
    pub want: broadcast::Sender<()>,
    pub link: Mutex<Option<Link>>,
    pub mount: PathBuf,
    net: Net,
    at: PathBuf,
    linking: tokio::sync::Mutex<()>,
}

impl App {
    async fn open(self: &Arc<Self>, l: &Link) -> Result<()> {
        let mut key = [0u8; 32];
        for (i, b) in key.iter_mut().enumerate() {
            *b = u8::from_str_radix(l.key.get(2 * i..2 * i + 2).context("key")?, 16)?;
        }
        let host: EndpointId = l.host.parse()?;
        let t = self.token.clone();
        let token: Token = Arc::new(move || {
            let t = t.clone();
            Box::pin(async move { t.get().await })
        });
        let d = Drive::start(self.net.clone(), SecretKey::from_bytes(&key), host, token).await?;
        if let Some(old) = self.remote.set(Some(d.clone())) {
            old.stop().await;
        }
        tokio::spawn(self.remote.clone().follow(d));
        let _ = self.remote.tell.send(remote::Tell::State);
        Ok(())
    }

    fn save(&self, l: Option<&Link>) -> Result<()> {
        let f = self.at.join("link.json");
        let Some(l) = l else {
            let _ = std::fs::remove_file(f);
            return Ok(());
        };
        let new = self.at.join("link.new");
        let _ = std::fs::remove_file(&new);
        let mut o = std::fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(&new)?;
        std::io::Write::write_all(&mut o, &serde_json::to_vec(l)?)?;
        o.sync_all()?;
        std::fs::rename(new, f)?;
        Ok(())
    }

    pub async fn link_with(self: &Arc<Self>, code: &str, laptop: &str) -> Result<(), &'static str> {
        let _one = self.linking.lock().await;
        let laptop = if laptop.is_empty() { std::fs::read_to_string("/etc/hostname").unwrap_or_default().trim().to_owned() } else { laptop.to_owned() };
        let laptop: String = laptop.chars().take(40).collect();
        if bmc_drive_core::link::read_code(code).is_none() {
            return Err("code");
        }
        let key: [u8; 32] = random();
        let got = client::link(&self.net, SecretKey::from_bytes(&key), code, &laptop).await.map_err(|e| {
            log::info!("linking: {e:#}");
            "nobody"
        })?;
        let Some((host, drive, person)) = got else { return Err("code") };
        let l = Link { key: hex(&key), host: host.to_string(), drive, person };
        let put = async {
            self.save(Some(&l))?;
            *locked(&self.link) = Some(l.clone());
            self.open(&l).await
        };
        put.await.map_err(|e: anyhow::Error| {
            log::warn!("linking: {e:#}");
            "failed"
        })
    }

    pub async fn unlink(&self) {
        let _one = self.linking.lock().await;
        *locked(&self.link) = None;
        let _ = self.save(None);
        if let Some(d) = self.remote.set(None) {
            d.stop().await;
        }
        self.remote.kept.clear();
        let _ = self.remote.tell.send(remote::Tell::State);
        let _ = self.remote.tell.send(remote::Tell::Changed(String::new()));
    }
}

fn folder(p: &Path) -> Result<()> {
    std::fs::DirBuilder::new().recursive(true).mode(0o700).create(p).with_context(|| format!("making {}", p.display()))
}

#[tokio::main]
async fn main() -> Result<()> {
    env_logger::Builder::new().filter_level(log::LevelFilter::Warn).parse_filters(&std::env::var("BMC_DRIVE_LOG").unwrap_or_default()).init();
    let env = |k: &str| std::env::var_os(k).filter(|v| !v.is_empty()).map(PathBuf::from);
    let home = env("HOME").context("no home folder")?;
    let at = env("XDG_DATA_HOME").unwrap_or_else(|| home.join(".local/share")).join("bmc/drive");
    let mount = home.join("Shared");
    let socket = env("XDG_RUNTIME_DIR").context("no XDG_RUNTIME_DIR")?.join("bmc-drive");
    folder(&at)?;

    // Left over from a crash: the folder is there but nothing answers behind it.
    if std::fs::metadata(&mount).is_err_and(|e| e.raw_os_error() == Some(libc::ENOTCONN)) {
        let _ = std::process::Command::new("fusermount3").args(["-uz", "--"]).arg(&mount).status();
    }
    folder(&mount)?;

    let keep = at.join("kept");
    folder(&keep)?;
    let remote = Remote::new(kept::Kept::open(keep.clone(), kept::reserve_for(&keep), !Path::new("/run/bmcplus/live").exists())?);
    let (want, _) = broadcast::channel(8);
    let app = Arc::new(App {
        remote: remote.clone(),
        token: Arc::new(Tokens { now: Mutex::default(), came: Notify::new(), want: want.clone() }),
        want,
        link: Mutex::default(),
        mount: mount.clone(),
        net: Net::read(&std::env::var("BMC_DRIVE_NET").unwrap_or_default())?,
        at: at.clone(),
        linking: Default::default(),
    });
    let old: Option<Link> = std::fs::read(at.join("link.json")).ok().and_then(|b| serde_json::from_slice(&b).ok());
    if let Some(l) = old {
        *locked(&app.link) = Some(l.clone());
        if let Err(e) = app.open(&l).await {
            log::error!("opening the link: {e:#}");
        }
    }
    tokio::spawn(kept::Kept::work(remote.clone()));

    use fuser::MountOption::*;
    let mut set = fuser::Config::default();
    set.mount_options = vec![FSName("bmc-shared".into()), Subtype("bmc".into()), NoSuid, NoDev, NoExec, NoAtime, DefaultPermissions];
    let fs = fuser::asynchronous::AsyncAdapter::with_runtime(fs::Shared::new(remote), tokio::runtime::Handle::current());
    let held = fuser::spawn_mount(fs, &mount, &set).context("showing the folder")?;

    let mut stop = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    let r = tokio::select! {
        r = desk::serve(app, &socket) => r,
        _ = stop.recv() => Ok(()),
        _ = tokio::signal::ctrl_c() => Ok(()),
    };
    let _ = std::fs::remove_file(&socket);
    tokio::task::spawn_blocking(move || held.umount_and_join()).await??;
    r
}
