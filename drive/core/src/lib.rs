//! The shared drive: one folder on a PC at home, reachable by linked laptops and nothing else.
pub mod account;
pub mod backup;
pub mod client;
pub mod host;
pub mod link;
pub mod names;
pub mod net;
pub mod proto;
pub mod store;

/// Random bytes from the system.
pub fn random<const N: usize>() -> [u8; N] {
    let mut b = [0; N];
    getrandom::fill(&mut b).expect("the system has no randomness");
    b
}

pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

pub fn now_ms() -> i64 {
    ms(std::time::SystemTime::now())
}

pub fn ms(t: std::time::SystemTime) -> i64 {
    match t.duration_since(std::time::UNIX_EPOCH) {
        Ok(d) => d.as_millis() as i64,
        Err(e) => -(e.duration().as_millis() as i64),
    }
}
