//! Linking a laptop with a code shown on the PC.
//!
//! Both ends stretch the code into a key for a short-lived meeting point and a separate proof key.
//! The meeting point's public half is visible to the servers that help the two find each other;
//! knowing it is useless without the proof key.
use anyhow::{Result, anyhow, bail};
use argon2::{Algorithm, Argon2, Params, Version};
use hmac::{Hmac, KeyInit, Mac};
use iroh::{EndpointId, SecretKey};
use sha2::Sha256;

/// No 0/O, 1/I/L or U.
const LETTERS: &[u8; 32] = b"23456789ABCDEFGHJKMNPQRSTVWXYZ*+";
const LENGTH: usize = 16;

pub struct Meeting {
    pub key: SecretKey,
    proof: [u8; 32],
}

/// 16 letters, 30 to choose from each: 78 random bits.
pub fn fresh_code() -> String {
    let mut out = String::new();
    while out.len() < LENGTH {
        let b = crate::random::<1>()[0] & 31;
        if b < 30 {
            out.push(LETTERS[b as usize] as char);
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
    (c.len() == LENGTH && c.bytes().all(|b| LETTERS[..30].contains(&b))).then_some(c)
}

/// Slow on purpose (about a tenth of a second and 64 MB). Run it off the async threads.
pub fn meeting(code: &str) -> Result<Meeting> {
    let Some(code) = read_code(code) else { bail!("not a code") };
    let params = Params::new(64 * 1024, 3, 1, Some(64)).map_err(|e| anyhow!("{e}"))?;
    let mut out = [0u8; 64];
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
        .hash_password_into(code.as_bytes(), b"bmcplus shared drive link v1", &mut out)
        .map_err(|e| anyhow!("{e}"))?;
    let (a, b) = out.split_at(32);
    Ok(Meeting { key: SecretKey::from_bytes(a.try_into()?), proof: b.try_into()? })
}

impl Meeting {
    fn mac(&self, laptop: &EndpointId, name: &str) -> Hmac<Sha256> {
        let mut m = Hmac::<Sha256>::new_from_slice(&self.proof).expect("any length works");
        m.update(b"laptop links");
        m.update(self.key.public().as_bytes());
        m.update(laptop.as_bytes());
        m.update(name.as_bytes());
        m
    }
    pub fn prove(&self, laptop: &EndpointId, name: &str) -> [u8; 32] {
        self.mac(laptop, name).finalize().into_bytes().into()
    }
    pub fn check(&self, laptop: &EndpointId, name: &str, proof: &[u8; 32]) -> bool {
        self.mac(laptop, name).verify_slice(proof).is_ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes_read_back() {
        let c = fresh_code();
        assert_eq!(c.len(), 16);
        assert_eq!(read_code(&pretty(&c)), Some(c.clone()));
        assert_eq!(read_code(&format!(" {} ", pretty(&c).to_lowercase())), Some(c.clone()));
        assert_eq!(read_code(&c[1..]), None);
        assert_eq!(read_code("OOOO-OOOO-OOOO-OOOO"), None);
        assert_ne!(c, fresh_code());
    }

    #[test]
    fn only_the_same_code_meets_and_proves() {
        let (a, b) = (fresh_code(), fresh_code());
        let (m, same, other) = (meeting(&a).unwrap(), meeting(&pretty(&a)).unwrap(), meeting(&b).unwrap());
        assert_eq!(m.key.public(), same.key.public());
        assert_ne!(m.key.public(), other.key.public());
        let laptop = SecretKey::from_bytes(&crate::random()).public();
        let stranger = SecretKey::from_bytes(&crate::random()).public();
        let proof = same.prove(&laptop, "Gateway");
        assert!(m.check(&laptop, "Gateway", &proof));
        assert!(!m.check(&stranger, "Gateway", &proof));
        assert!(!m.check(&laptop, "Other", &proof));
        assert!(!m.check(&laptop, "Gateway", &other.prove(&laptop, "Gateway")));
    }
}
