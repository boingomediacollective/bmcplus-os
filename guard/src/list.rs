//! The list of known harmful files. It comes from ClamAV, whose own program needs over a gigabyte of memory to use it.
//! Here it becomes one sorted file of short fingerprints that is searched on the drive, so it takes almost no memory.
//!
//! Only ClamAV's exact fingerprints are used (whole files, and parts of Windows programs). Its patterns are not.

use std::collections::HashSet;
use std::fs::File;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::unix::fs::FileExt;
use std::path::Path;

const MAGIC: &[u8; 8] = b"BMCLIST1";
const KINDS: &[&str] = &["Trojan", "Ransomware", "Worm", "Virus", "Backdoor", "Spyware", "Keylogger", "Rootkit", "Miner", "Coinminer", "Adware", "Downloader", "Dropper", "Exploit", "Stealer", "Infostealer", "Loader", "Packed", "Malware", "Tool"];
const HARMLESS: u8 = 255;

#[derive(Clone, Copy, PartialEq)]
pub enum What { File = 1, Part = 2 }

/// A short key for a fingerprint. 64 bits of it are plenty: a chance match is less likely than a broken disk.
fn key(what: What, size: Option<u64>, hash: &[u8]) -> u64 {
    let mut k = u64::from_le_bytes(hash[..8].try_into().unwrap());
    let salt = (what as u64) << 60 ^ (hash.len() as u64) << 52 ^ size.map_or(0, |s| s + 1);
    k ^= salt.wrapping_mul(0x9e37_79b9_7f4a_7c15);
    k
}

pub struct List { file: File, n: u64 }

impl List {
    pub fn open(path: &Path) -> io::Result<List> {
        let file = File::open(path)?;
        let mut head = [0u8; 16];
        file.read_exact_at(&mut head, 0)?;
        let n = u64::from_le_bytes(head[8..].try_into().unwrap());
        if &head[..8] != MAGIC || n.checked_mul(9).and_then(|x| x.checked_add(16)) != Some(file.metadata()?.len()) {
            return Err(io::ErrorKind::InvalidData.into());
        }
        Ok(List { file, n })
    }
    pub fn len(&self) -> u64 { self.n }

    fn find(&self, k: u64) -> Option<u8> {
        // Fingerprints are spread evenly, so guess the place first, then halve.
        let at = |i: u64| { let mut b = [0u8; 8]; self.file.read_exact_at(&mut b, 16 + i * 8).ok().map(|_| u64::from_le_bytes(b)) };
        let (mut low, mut high) = (0, self.n);
        let guess = ((k as u128 * self.n as u128) >> 64) as u64;
        let room = 4096;
        if guess > room && at(guess - room)? <= k { low = guess - room; }
        if guess + room < self.n && at(guess + room)? > k { high = guess + room; }
        while low < high {
            let mid = (low + high) / 2;
            let v = at(mid)?;
            if v == k {
                let mut b = [0u8; 1];
                self.file.read_exact_at(&mut b, 16 + self.n * 8 + mid).ok()?;
                return Some(b[0]);
            }
            if v < k { low = mid + 1 } else { high = mid }
        }
        None
    }

    /// Err(()) means the list says it is harmless.
    pub fn look(&self, what: What, size: u64, hash: &[u8]) -> Result<Option<&'static str>, ()> {
        match self.find(key(what, Some(size), hash)).or_else(|| self.find(key(what, None, hash))) {
            Some(HARMLESS) => Err(()),
            Some(k) => Ok(Some(KINDS.get(k as usize).copied().unwrap_or("Malware"))),
            None => Ok(None),
        }
    }
}

fn unhex(s: &str) -> Option<Vec<u8>> {
    if !matches!(s.len(), 32 | 40 | 64) || !s.is_ascii() { return None; }
    (0..s.len() / 2).map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).ok()).collect()
}
fn kind_of(name: &str) -> u8 {
    let mut words = name.split(['.', '-', '_']).skip(1);
    words.find_map(|w| KINDS.iter().position(|k| k.eq_ignore_ascii_case(w))).unwrap_or(18) as u8
}

#[derive(Default)]
pub struct Builder { all: Vec<(u64, u8)>, fine: HashSet<u64>, ignore: HashSet<String> }

impl Builder {
    /// One of the text files inside ClamAV's databases, told apart by its ending.
    pub fn text(&mut self, ending: &str, r: impl Read) -> io::Result<()> {
        let mut r = BufReader::with_capacity(1 << 18, r);
        let mut line = vec![];
        loop {
            line.clear();
            if r.by_ref().take(1 << 16).read_until(b'\n', &mut line)? == 0 { return Ok(()); }
            let Ok(l) = std::str::from_utf8(&line) else { continue };
            let l = l.trim();
            let f: Vec<&str> = l.splitn(4, ':').collect();
            let (what, hash, size, name) = match (ending, f.as_slice()) {
                ("ign2", [n, ..]) => { self.ignore.insert(n.to_string()); continue; }
                ("ign", [_, _, n, ..]) => { self.ignore.insert(n.to_string()); continue; }
                ("hdb" | "hsb" | "fp" | "sfp", [h, s, n, ..]) => (What::File, h, s, n),
                ("mdb" | "msb", [s, h, n, ..]) => (What::Part, h, s, n),
                _ => continue,
            };
            let Some(hash) = unhex(hash) else { continue };
            let size = match *size { "*" => None, s => match s.parse() { Ok(s) => Some(s), Err(_) => continue } };
            let k = key(what, size, &hash);
            if ending.ends_with("fp") { self.fine.insert(k); continue; }
            if name.starts_with("PUA.") { continue; }
            if self.ignore.contains(*name) { continue; }
            self.all.push((k, kind_of(name)));
        }
    }

    /// A .cvd or .cld file: 512 bytes about it, then an archive. Freshclam has already checked ClamAV's signature on it.
    pub fn database(&mut self, path: &Path) -> io::Result<()> {
        // Twice, so the switched-off names are known before the fingerprints are read.
        for first in [true, false] {
            let mut f = File::open(path)?;
            let mut head = [0u8; 512];
            f.read_exact(&mut head)?;
            if !head.starts_with(b"ClamAV-VDB:") { return Err(io::ErrorKind::InvalidData.into()); }
            let mut f = BufReader::with_capacity(1 << 18, f);
            let packed = f.fill_buf()?.starts_with(&[0x1f, 0x8b]);
            let inner: Box<dyn Read> = if packed { Box::new(flate2::bufread::GzDecoder::new(f)) } else { Box::new(f) };
            let mut tar = tar::Archive::new(inner);
            for e in tar.entries()? {
                let e = e?;
                let name = e.path()?.to_string_lossy().into_owned();
                let ending = name.rsplit('.').next().unwrap_or("").to_string();
                if ending.starts_with("ign") == first { self.text(&ending, e)?; }
            }
        }
        Ok(())
    }

    pub fn write(mut self, path: &Path) -> io::Result<u64> {
        self.all.extend(self.fine.iter().map(|&k| (k, HARMLESS)));
        // Harmless wins over harmful when both are there.
        self.all.sort_unstable_by_key(|&(k, w)| (k, std::cmp::Reverse(w)));
        self.all.dedup_by_key(|x| x.0);
        let part = path.with_extension("part");
        let mut f = io::BufWriter::new(File::create(&part)?);
        f.write_all(MAGIC)?;
        f.write_all(&(self.all.len() as u64).to_le_bytes())?;
        for (k, _) in &self.all { f.write_all(&k.to_le_bytes())?; }
        for (_, w) in &self.all { f.write_all(&[*w])?; }
        f.into_inner().map_err(|e| e.into_error())?.sync_all()?;
        std::fs::rename(part, path)?;
        Ok(self.all.len() as u64)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn finds_what_was_put_in() {
        let dir = std::env::temp_dir().join(format!("bmclist{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let mut b = Builder::default();
        b.text("ign2", &b"Win.Trojan.Off-1\n"[..]).unwrap();
        let many: String = (0..20000u32).map(|i| format!("{:032x}:{}:Win.Trojan.X-{i}\n", (i as u128 + 1).wrapping_mul(0x1234_5678_9abc_def1_2345_6789), i)).collect();
        b.text("hdb", many.as_bytes()).unwrap();
        b.text("hdb", &b"00112233445566778899aabbccddeeff:7:Win.Trojan.Off-1\n00112233445566778899aabbccddeef0:7:PUA.Win.Tool-1\nnonsense\n:::\n"[..]).unwrap();
        b.text("hsb", format!("{}:*:Unix.Ransomware.Y-1:73\n", "ab".repeat(32)).as_bytes()).unwrap();
        b.text("mdb", &b"4096:0123456789abcdef0123456789abcdef:Win.Worm.Z-1\n"[..]).unwrap();
        b.text("sfp", format!("{}:*:Good.File:73\n", "cd".repeat(32)).as_bytes()).unwrap();
        b.text("hsb", format!("{}:*:Win.Trojan.Wrong-1:73\n", "cd".repeat(32)).as_bytes()).unwrap();
        let p = dir.join("list");
        assert_eq!(b.write(&p).unwrap(), 20003);
        let l = List::open(&p).unwrap();
        for i in (0..20000u32).step_by(97) {
            let h = unhex(&format!("{:032x}", (i as u128 + 1).wrapping_mul(0x1234_5678_9abc_def1_2345_6789))).unwrap();
            assert_eq!(l.look(What::File, i as u64, &h), Ok(Some("Trojan")));
            assert_eq!(l.look(What::File, i as u64 + 1, &h), Ok(None));
            assert_eq!(l.look(What::Part, i as u64, &h), Ok(None));
        }
        assert_eq!(l.look(What::File, 99, &[0xab; 32]), Ok(Some("Ransomware")));
        assert_eq!(l.look(What::File, 99, &[0xcd; 32]), Err(()));
        assert_eq!(l.look(What::Part, 4096, &unhex("0123456789abcdef0123456789abcdef").unwrap()), Ok(Some("Worm")));
        assert_eq!(l.look(What::File, 7, &unhex("00112233445566778899aabbccddeeff").unwrap()), Ok(None));
        std::fs::write(&p, b"BMCLIST1\xff\xff\xff\xff\xff\xff\xff\xff").unwrap();
        assert!(List::open(&p).is_err());
        std::fs::remove_dir_all(dir).unwrap();
    }
}
