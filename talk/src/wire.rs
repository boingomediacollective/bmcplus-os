//! What the two laptops say to each other: JSON with its length in front, on one stream each way.
use crate::book::Entry;
use anyhow::{Result, ensure};
use iroh::endpoint::{RecvStream, SendStream};
use serde::{Deserialize, Serialize, de::DeserializeOwned};

pub const ALPN: &[u8] = b"bmcplus/talk/1";
pub const LINK_ALPN: &[u8] = b"bmcplus/talk-link/1";
/// Why a connection was closed.
pub const REPLACED: u32 = 1;
pub const NOT_LINKED: u32 = 7;
const LONGEST: usize = 128 << 10;

#[derive(Serialize, Deserialize, Clone, Copy, Debug, Default, PartialEq)]
pub struct Live {
    pub mic: bool,
    pub camera: bool,
    pub screen: bool,
    pub sound: bool,
}

#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq)]
#[serde(rename_all = "lowercase")]
pub enum Help {
    /// May I use your laptop?
    Ask,
    /// Please use my laptop.
    Offer,
    Yes,
    No,
    Stop,
}

/// A move of the helper's pointer or keys. Places are parts of 1.
#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq)]
#[serde(rename_all = "lowercase")]
pub enum Input {
    Move(f32, f32),
    Button(u32, bool),
    Wheel(f32, f32),
    Key(u32, bool),
}

impl Input {
    pub fn fine(&self) -> bool {
        match *self {
            Input::Move(x, y) => (0. ..=1.).contains(&x) && (0. ..=1.).contains(&y),
            Input::Button(b, _) => (0x110..=0x117).contains(&b),
            Input::Wheel(x, y) => x.abs() <= 50. && y.abs() <= 50.,
            // Letters, arrows and the like. Power, sleep and other laptop keys stay the owner's.
            Input::Key(k, _) => matches!(k, 1..=88 | 96..=111 | 125..=127 | 183..=194),
        }
    }
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(tag = "t", rename_all = "lowercase")]
pub enum Msg {
    Hello { name: String, have: u64, seen: u64, #[serde(default)] call: u64 },
    Line { line: Entry },
    Have { seq: u64 },
    Seen { seq: u64 },
    Typing { on: bool },
    Ring { call: u64, video: bool, #[serde(default)] help: bool },
    Take { call: u64 },
    End { call: u64, why: String },
    Live { call: u64, live: Live },
    Help { call: u64, say: Help },
    Input { call: u64, input: Input },
    #[serde(other)]
    New,
}

#[derive(Serialize, Deserialize, Debug)]
pub struct WantFile {
    pub seq: u64,
    pub n: usize,
    pub from: u64,
}

pub async fn put<T: Serialize>(s: &mut SendStream, what: &T) -> Result<()> {
    let b = serde_json::to_vec(what)?;
    ensure!(b.len() <= LONGEST, "too long to send");
    s.write_all(&(b.len() as u32).to_be_bytes()).await?;
    s.write_all(&b).await?;
    Ok(())
}

pub async fn get<T: DeserializeOwned>(s: &mut RecvStream) -> Result<T> {
    let mut n = [0; 4];
    s.read_exact(&mut n).await?;
    let n = u32::from_be_bytes(n) as usize;
    ensure!(n <= LONGEST, "too long to read");
    let mut b = vec![0; n];
    s.read_exact(&mut b).await?;
    Ok(serde_json::from_slice(&b)?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_sensible_input_gets_through() {
        for good in [Input::Move(0., 1.), Input::Button(0x110, true), Input::Wheel(0., -3.), Input::Key(30, true), Input::Key(125, false)] {
            assert!(good.fine(), "{good:?}");
        }
        for bad in [Input::Move(f32::NAN, 0.), Input::Move(1.1, 0.), Input::Button(30, true), Input::Wheel(1e9, 0.), Input::Key(116, true), Input::Key(142, true), Input::Key(0, true), Input::Key(9999, true)] {
            assert!(!bad.fine(), "{bad:?}");
        }
    }

    #[test]
    fn newer_words_are_skipped() {
        assert!(matches!(serde_json::from_str::<Msg>(r#"{"t":"dance","x":1}"#).unwrap(), Msg::New));
        let line = r#"{"t":"line","line":{"seq":1,"at":2,"is":"say","text":"hi"}}"#;
        assert!(matches!(serde_json::from_str::<Msg>(line).unwrap(), Msg::Line { .. }));
    }
}
