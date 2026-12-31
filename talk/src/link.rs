//! Linking two laptops with a code one of them shows.
//!
//! Both stretch the code into a key for a short-lived meeting point and a proof key. Only the meeting
//! point's public half is visible to the servers that help them meet. Each then proves it knows the code
//! for its own lasting key, so neither can be swapped for a stranger's.
use anyhow::{Result, anyhow, bail};
use argon2::{Algorithm, Argon2, Params, Version};
use hmac::{Hmac, KeyInit, Mac};
use iroh::{EndpointId, SecretKey};
use sha2::Sha256;

/// No 0/O, 1/I/L or U.
const LETTERS: &[u8; 30] = b"23456789ABCDEFGHJKMNPQRSTVWXYZ";
const LENGTH: usize = 16;

pub fn random<const N: usize>() -> [u8; N] {
    let mut b = [0; N];
    getrandom::fill(&mut b).expect("the system gives random numbers");
    b
}

pub fn fresh_code() -> String {
    let mut out = String::new();
    while out.len() < LENGTH {
        let b = (random::<1>()[0] & 31) as usize;
        if b < LETTERS.len() {
            out.push(LETTERS[b] as char);
        }
    }
    out
}

pub fn pretty(code: &str) -> String {
    code.as_bytes().chunks(4).map(|c| String::from_utf8_lossy(c).into_owned()).collect::<Vec<_>>().join("-")
}

/// What someone typed, forgiving case, spaces and dashes.
pub fn read_code(typed: &str) -> Option<String> {
    let c: String = typed.chars().filter(|c| !c.is_whitespace() && !"-–—".contains(*c)).map(|c| c.to_ascii_uppercase()).collect();
    (c.len() == LENGTH && c.bytes().all(|b| LETTERS.contains(&b))).then_some(c)
}

pub struct Meeting {
    pub key: SecretKey,
    proof: [u8; 32],
}

/// Slow on purpose. Run it off the async threads.
pub fn meeting(code: &str) -> Result<Meeting> {
    let Some(code) = read_code(code) else { bail!("not a code") };
    let params = Params::new(64 * 1024, 3, 1, Some(64)).map_err(|e| anyhow!("{e}"))?;
    let mut out = [0u8; 64];
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
        .hash_password_into(code.as_bytes(), b"bmcplus talk link v1", &mut out)
        .map_err(|e| anyhow!("{e}"))?;
    let (a, b) = out.split_at(32);
    Ok(Meeting { key: SecretKey::from_bytes(a.try_into()?), proof: b.try_into()? })
}

impl Meeting {
    /// `side` is "shows" or "types", so one side's proof can't be played back as the other's.
    fn mac(&self, side: &str, shows: &EndpointId, types: &EndpointId, name: &str) -> Hmac<Sha256> {
        let mut m = Hmac::<Sha256>::new_from_slice(&self.proof).expect("any length works");
        m.update(side.as_bytes());
        m.update(shows.as_bytes());
        m.update(types.as_bytes());
        m.update(name.as_bytes());
        m
    }
    pub fn prove(&self, side: &str, shows: &EndpointId, types: &EndpointId, name: &str) -> [u8; 32] {
        self.mac(side, shows, types, name).finalize().into_bytes().into()
    }
    pub fn check(&self, side: &str, shows: &EndpointId, types: &EndpointId, name: &str, proof: &[u8]) -> bool {
        self.mac(side, shows, types, name).verify_slice(proof).is_ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes_read_back() {
        let c = fresh_code();
        assert_eq!(read_code(&pretty(&c)), Some(c.clone()));
        assert_eq!(read_code(&format!(" {} ", pretty(&c).to_lowercase())), Some(c.clone()));
        assert_eq!(read_code(&c[1..]), None);
        assert_eq!(read_code("OOOO-OOOO-OOOO-OOOO"), None);
    }

    #[test]
    fn a_proof_fits_one_code_one_side_and_one_laptop() {
        let c = fresh_code();
        let (m, same, other) = (meeting(&c).unwrap(), meeting(&pretty(&c)).unwrap(), meeting(&fresh_code()).unwrap());
        assert_eq!(m.key.public(), same.key.public());
        let id = || SecretKey::from_bytes(&random()).public();
        let (a, b, stranger) = (id(), id(), id());
        let p = same.prove("types", &a, &b, "Alex");
        assert!(m.check("types", &a, &b, "Alex", &p));
        assert!(!m.check("shows", &a, &b, "Alex", &p));
        assert!(!m.check("types", &a, &stranger, "Alex", &p));
        assert!(!m.check("types", &a, &b, "Sam", &p));
        assert!(!other.check("types", &a, &b, "Alex", &p));
    }
}
