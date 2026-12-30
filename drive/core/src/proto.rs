//! What a laptop and the PC say to each other. One stream per request: a framed request, then raw
//! bytes for a write; back comes a framed answer, then raw bytes for a read.
use anyhow::{Result, bail};
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

pub const DRIVE: &[u8] = b"bmcplus/drive/1";
pub const LINK: &[u8] = b"bmcplus/link/1";
pub const PIECE: usize = 1 << 20;
pub const BIGGEST_REQUEST: usize = 64 << 10;
pub const BIGGEST_ANSWER: usize = 32 << 20;

/// Which exact version of a file: changes whenever the file does.
pub type Version = String;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Entry {
    pub name: String,
    pub folder: bool,
    pub size: u64,
    pub changed: i64,
    pub version: Version,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Binned {
    pub id: String,
    pub name: String,
    /// Where it was, for putting it back.
    pub path: String,
    pub folder: bool,
    pub size: u64,
    pub by: String,
    pub when: i64,
    /// An older version that a save replaced, not something anyone deleted.
    pub replaced: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub enum Ask {
    /// Always first. Again whenever the sign-in is refreshed.
    Hello { token: String },
    List { path: String },
    Stat { path: String },
    Read { path: String, version: Version, offset: u64, len: u32 },
    /// Start an upload. `keep` starts from what the file holds now.
    Begin { path: String, keep: bool },
    Write { stage: String, offset: u64 },
    Resize { stage: String, len: u64 },
    ReadStage { stage: String, offset: u64, len: u32 },
    /// Put a finished upload in place. `base` is the version it started from, if there was one.
    Commit { stage: String, path: String, base: Option<Version>, changed: Option<i64> },
    Abort { stage: String },
    SetTime { path: String, changed: i64 },
    MakeFolder { path: String },
    /// `base`: the version of `to` last seen here, when `to` may be replaced.
    Move { from: String, to: String, replace: bool, base: Option<Version> },
    /// `empty_only` is what rmdir means.
    Delete { path: String, empty_only: bool },
    Trash,
    PutBack { id: String },
    Room,
    /// Stays open and sends `Event`s.
    Watch,
    /// What both laptops keep a copy of, and which drive says so.
    Projects,
    SetProject { path: String, on: bool },
}

impl Ask {
    /// Asked twice, these must still happen once.
    pub fn changes(&self) -> bool {
        use Ask::*;
        matches!(self, Begin { .. } | Commit { .. } | SetTime { .. } | MakeFolder { .. } | Move { .. } | Delete { .. } | PutBack { .. } | SetProject { .. })
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Request {
    /// Random; an answer lost on the way is given again, not worked out twice.
    pub id: u64,
    pub ask: Ask,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub enum Answer {
    Welcome { drive: String, person: String },
    Entries(Vec<Entry>),
    Entry(Entry),
    /// Raw bytes follow.
    Data,
    Stage(String),
    /// Where it ended up. `clash` when that isn't where it was meant to go.
    Saved { path: String, entry: Entry, clash: bool },
    Trash(Vec<Binned>),
    Room { total: u64, free: u64 },
    Done,
    Fault(Fault),
    Projects { drive: String, paths: Vec<String> },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Fault {
    NotFound,
    Exists,
    NotEmpty,
    IsFolder,
    NotFolder,
    BadName,
    /// Open in another program on the PC.
    Busy,
    Full,
    /// The file changed while it was being read.
    Changed,
    /// The external drive isn't plugged in.
    DriveGone,
    /// Sign in to BMC+ again.
    SignIn,
    /// Signed in with a different BMC+ account than this laptop was linked with.
    WrongAccount,
    TooMuch,
    Failed,
    /// The PC can't be reached. Only ever made on the laptop.
    Off,
}

impl std::fmt::Display for Fault {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for Fault {}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub enum Event {
    /// Too much changed to list it.
    Anything,
    /// Something in this folder changed.
    Changed { folder: String },
    /// Two people changed one file: `theirs` is the copy `by` saved.
    Clash { path: String, copy: String, by: String },
    /// Who has the drive open right now, and whether it is plugged in.
    Here { people: Vec<String>, plugged: bool },
    TrashChanged,
    Projects,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LinkAsk {
    pub proof: [u8; 32],
    pub laptop: String,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub enum LinkAnswer {
    Linked { host: [u8; 32], drive: String, person: String },
    No,
}

pub async fn send<T: Serialize>(to: &mut (impl AsyncWrite + Unpin), what: &T) -> Result<()> {
    let body = postcard::to_stdvec(what)?;
    to.write_all(&(body.len() as u32).to_be_bytes()).await?;
    to.write_all(&body).await?;
    Ok(())
}

pub async fn receive<T: DeserializeOwned>(from: &mut (impl AsyncRead + Unpin), most: usize) -> Result<T> {
    let mut n = [0; 4];
    from.read_exact(&mut n).await?;
    let n = u32::from_be_bytes(n) as usize;
    if n > most {
        bail!("message of {n} bytes is too long");
    }
    // Grows as bytes arrive, so a big claimed length costs nothing by itself.
    let mut body = Vec::new();
    from.take(n as u64).read_to_end(&mut body).await?;
    if body.len() != n {
        bail!("message cut short");
    }
    Ok(postcard::from_bytes(&body)?)
}
