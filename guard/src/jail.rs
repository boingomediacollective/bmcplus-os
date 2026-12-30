//! Files that were set aside. Only root can read them, and each can be put back where it was.

use crate::sys;
use serde_json::{json, Value};
use std::fs::{self, File};
use std::io::{self, Read, Seek, Write};
use std::os::fd::AsRawFd;
use std::os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};

pub struct Jail { pub dir: PathBuf, pub roots: Vec<PathBuf>, pub uid: u32 }

/// Turned around, so that no other program or backup mistakes it for something that can run.
struct Flip<T>(T);
impl<T: Read> Read for Flip<T> {
    fn read(&mut self, b: &mut [u8]) -> io::Result<usize> {
        let n = self.0.read(b)?;
        b[..n].iter_mut().for_each(|x| *x ^= 0xa5);
        Ok(n)
    }
}

pub fn now() -> u64 { std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs()) }

impl Jail {
    /// Only the person's own places. Root never moves anything anywhere else.
    pub fn may_touch(&self, path: &Path) -> bool { self.roots.iter().any(|r| path.starts_with(r) && path != r) }

    /// Moves an open file away. Browsers rename a download the moment it is done, so try again when it just moved.
    pub fn take(&self, f: &File, about: Value) -> io::Result<Value> {
        for _ in 0..5 {
            match self.take_once(f, about.clone()) {
                Err(e) if e.kind() == io::ErrorKind::NotFound => std::thread::sleep(std::time::Duration::from_millis(50)),
                r => return r,
            }
        }
        self.take_once(f, about)
    }
    fn take_once(&self, f: &File, about: Value) -> io::Result<Value> {
        let path = sys::path_of(f.as_raw_fd()).ok_or(io::ErrorKind::NotFound)?;
        let m = f.metadata()?;
        if !self.may_touch(&path) || m.uid() != self.uid || !m.is_file() { return Err(io::ErrorKind::PermissionDenied.into()); }
        let (parent, name) = (sys::open_dir(path.parent().unwrap())?, path.file_name().ok_or(io::ErrorKind::NotFound)?);
        let same = || sys::stat_in(&parent, name).map_or(false, |s| s.st_ino == m.ino() && s.st_dev == m.dev());
        if !same() { return Err(io::ErrorKind::NotFound.into()); }

        let mut id = [0u8; 8];
        File::open("/dev/urandom")?.read_exact(&mut id)?;
        let id = crate::judge::hex(&id);
        let dir = self.dir.join(&id);
        fs::DirBuilder::new().mode(0o700).recursive(true).create(&dir)?;
        let kept = (|| {
            let mut to = fs::OpenOptions::new().write(true).create_new(true).mode(0o400).open(dir.join("file"))?;
            let mut from = f.try_clone()?;
            from.rewind()?;
            io::copy(&mut Flip(from), &mut to)?;
            to.sync_all()?;
            let mut about = about;
            about["id"] = json!(id);
            about["path"] = json!(path.to_string_lossy());
            about["name"] = json!(name.to_string_lossy());
            about["time"] = json!(now());
            about["size"] = json!(m.len());
            about["mode"] = json!(m.mode() & 0o777);
            let mut a = File::create(dir.join("about.json"))?;
            a.write_all(about.to_string().as_bytes())?;
            a.sync_all()?;
            if !same() { return Err(io::ErrorKind::NotFound.into()); }
            sys::unlink_in(&parent, name)?;
            Ok(about)
        })();
        if kept.is_err() { let _ = fs::remove_dir_all(&dir); }
        kept
    }

    pub fn all(&self) -> Vec<Value> {
        let mut v: Vec<Value> = fs::read_dir(&self.dir).into_iter().flatten().flatten().filter_map(|e| serde_json::from_slice(&fs::read(e.path().join("about.json")).ok()?).ok()).collect();
        v.sort_by_key(|a| std::cmp::Reverse(a["time"].as_u64()));
        v
    }
    fn at(&self, id: &str) -> io::Result<PathBuf> {
        if id.len() != 16 || !id.bytes().all(|b| b.is_ascii_hexdigit()) { return Err(io::ErrorKind::InvalidInput.into()); }
        Ok(self.dir.join(id))
    }
    pub fn drop_for_good(&self, id: &str) -> io::Result<()> { fs::remove_dir_all(self.at(id)?) }

    /// Puts it back and says where.
    pub fn put_back(&self, id: &str, home: &Path) -> io::Result<(PathBuf, Value)> {
        let dir = self.at(id)?;
        let about: Value = serde_json::from_slice(&fs::read(dir.join("about.json"))?)?;
        let was = PathBuf::from(about["path"].as_str().unwrap_or(""));
        let name = was.file_name().ok_or(io::ErrorKind::InvalidData)?.to_os_string();
        let old = was.parent().filter(|_| self.may_touch(&was)).and_then(|p| Some((sys::open_dir(p).ok()?, p.to_path_buf())));
        let (parent, place) = match old {
            Some((d, p)) if d.metadata()?.uid() == self.uid => (d, p),
            _ => (sys::open_dir(&home.join("Downloads")).or_else(|_| sys::open_dir(home))?, if home.join("Downloads").is_dir() { home.join("Downloads") } else { home.into() }),
        };
        for n in 0..100 {
            let mut to_name = name.clone();
            if n > 0 { to_name = format!("{n} {}", name.to_string_lossy()).into(); }
            let mut to = match sys::create_in(&parent, &to_name) {
                Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
                r => r?,
            };
            let r = io::copy(&mut Flip(File::open(dir.join("file"))?), &mut to).and_then(|_| {
                // A stick with Windows' file system has no owners; there these two just don't work.
                unsafe { libc::fchown(to.as_raw_fd(), self.uid, self.uid); libc::fchmod(to.as_raw_fd(), about["mode"].as_u64().unwrap_or(0o644) as u32 & 0o777); }
                to.sync_all()
            });
            if let Err(e) = r { let _ = sys::unlink_in(&parent, &to_name); return Err(e); }
            fs::remove_dir_all(&dir)?;
            return Ok((place.join(to_name), about));
        }
        Err(io::ErrorKind::AlreadyExists.into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn takes_and_puts_back() {
        let top = std::env::temp_dir().canonicalize().unwrap().join(format!("bmcjail{}", std::process::id()));
        let home = top.join("home");
        fs::create_dir_all(home.join("Downloads")).unwrap();
        let uid = unsafe { libc::getuid() };
        let j = Jail { dir: top.join("jail"), roots: vec![home.clone()], uid };
        let p = home.join("Downloads/a b.exe");
        fs::write(&p, b"hello").unwrap();
        let f = File::open(&p).unwrap();
        let a = j.take(&f, json!({"what": "Test"})).unwrap();
        assert!(!p.exists());
        assert_eq!(j.all().len(), 1);
        fs::write(&p, b"other").unwrap();
        let (back, about) = j.put_back(a["id"].as_str().unwrap(), &home).unwrap();
        assert_eq!((back.file_name().unwrap().to_str().unwrap(), about["what"].as_str()), ("1 a b.exe", Some("Test")));
        assert_eq!(fs::read(back).unwrap(), b"hello");
        assert!(j.all().is_empty() && j.put_back("../../etc", &home).is_err());

        // Never outside the person's places, and never through a link.
        let out = top.join("outside");
        fs::write(&out, b"x").unwrap();
        assert!(j.take(&File::open(&out).unwrap(), json!({})).is_err() && out.exists());
        let f = File::open(&p).unwrap();
        fs::rename(home.join("Downloads"), top.join("moved")).unwrap();
        std::os::unix::fs::symlink(top.join("moved"), home.join("Downloads")).unwrap();
        assert!(j.take(&f, json!({})).is_err());
        assert!(sys::open(&home.join("Downloads/a b.exe"), libc::O_RDONLY, 0).is_err());
        fs::remove_dir_all(top).unwrap();
    }
}
