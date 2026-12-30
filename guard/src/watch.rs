//! Watches the person's files: what was just saved, what is about to run, and programs that scramble many files at once.

use crate::judge::kind_of;
use crate::serve::Core;
use crate::sys::{path_of, Note, Notes};
use std::collections::{HashMap, HashSet, VecDeque};
use std::fs::{self, File};
use std::os::fd::AsRawFd;
use std::os::unix::fs::{FileExt, MetadataExt};
use std::path::{Path, PathBuf};
use std::sync::{mpsc, Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

/// Files waiting for a look. The first ones are kept open, so renaming them doesn't lose them.
#[derive(Default)]
pub struct Queue { q: Mutex<VecDeque<(Option<File>, PathBuf)>>, more: Condvar }
const HELD: usize = 400;
const MOST: usize = 200_000;

impl Queue {
    pub fn put(&self, f: File, path: PathBuf) {
        let mut q = self.q.lock().unwrap();
        if q.len() < MOST { let keep = q.len() < HELD; q.push_back((keep.then_some(f), path)); }
        self.more.notify_one();
    }
    fn next(&self) -> (Option<File>, PathBuf) {
        let mut q = self.q.lock().unwrap();
        loop {
            if let Some(x) = q.pop_front() { return x; }
            q = self.more.wait(q).unwrap();
        }
    }
    pub fn len(&self) -> usize { self.q.lock().unwrap().len() }
}

/// Every drive the person's files are on. Called again when one is plugged in.
pub fn mark(core: &Core, saved: i32, runs: i32, done: &mut HashSet<u64>) {
    let mut places = core.places.watched.clone();
    for l in fs::read_to_string("/proc/self/mountinfo").unwrap_or_default().lines() {
        let Some(p) = l.split(' ').nth(4) else { continue };
        let p = PathBuf::from(p.replace("\\040", " "));
        if core.places.media.iter().any(|m| p.starts_with(m)) { places.push(p); }
    }
    let mut now = HashSet::new();
    for p in places {
        let Ok(m) = fs::metadata(&p) else { continue };
        now.insert(m.dev());
        if done.contains(&m.dev()) { continue; }
        for (fd, what) in [(saved, libc::FAN_CLOSE_WRITE), (runs, libc::FAN_OPEN_EXEC_PERM)] {
            if let Err(e) = Notes::mark(fd, &p, what) { eprintln!("can't watch {}: {e}", p.display()); }
        }
    }
    *done = now;
}

pub fn start(core: &Arc<Core>) -> std::io::Result<()> {
    let (mut saved, mut runs) = (Notes::new(false)?, Notes::new(true)?);
    let (sfd, rfd) = (saved.raw(), runs.raw());

    // Answers must never wait for a program of our own that waits for an answer, so this thread only answers or hands on.
    let (to, from) = mpsc::channel::<Note>();
    let c = core.clone();
    std::thread::spawn(move || loop {
        for n in runs.read().unwrap_or_default() {
            let ours = n.pid != std::process::id() as i32 && c.on() && n.file.as_ref().and_then(|f| f.metadata().ok()).map_or(false, |m| m.uid() == c.places.uid && m.is_file());
            if ours { let _ = to.send(n); } else { Notes::answer(rfd, n, true); }
        }
    });
    let c = core.clone();
    std::thread::spawn(move || for n in from {
        let allow = n.file.as_ref().map_or(true, |f| c.may_run(f));
        Notes::answer(rfd, n, allow);
    });

    let c = core.clone();
    std::thread::spawn(move || {
        let mut scramble = Scramble::default();
        loop {
            for n in saved.read().unwrap_or_default() {
                let Some(f) = n.file else { continue };
                if n.pid == std::process::id() as i32 || !c.on() { continue; }
                let Ok(m) = f.metadata() else { continue };
                if !m.is_file() || m.uid() != c.places.uid || m.len() == 0 { continue; }
                let mut top = [0u8; 4096];
                let Ok(len) = f.read_at(&mut top, 0) else { continue };
                let Some(path) = path_of(f.as_raw_fd()) else { continue };
                if let Some(hit) = scramble.saw(&c, n.pid, &path, &m, &top[..len]) { c.pause(hit); }
                if kind_of(&top[..len]).is_some() { c.queue.put(f, path); }
            }
        }
    });
    let c = core.clone();
    std::thread::spawn(move || loop {
        let (f, path) = c.queue.next();
        let f = f.or_else(|| crate::sys::open(&path, libc::O_RDONLY | libc::O_NONBLOCK, 0).ok());
        if let (true, Some(f)) = (c.on(), f) { c.look(&f, false); }
        if c.queue.len() == 0 { c.tell(); }
    });

    let c = core.clone();
    std::thread::spawn(move || {
        let mut done = HashSet::new();
        let mounts = File::open("/proc/self/mountinfo");
        loop {
            mark(&c, sfd, rfd, &mut done);
            let Ok(m) = &mounts else { return };
            let mut p = libc::pollfd { fd: m.as_raw_fd(), events: libc::POLLPRI, revents: 0 };
            unsafe { libc::poll(&mut p, 1, 60_000) };
            std::thread::sleep(Duration::from_millis(300));
        }
    });
    Ok(())
}

// ---- Programs that scramble files

pub struct Hit { pub group: Option<String>, pub pid: i32, pub name: String, pub files: Vec<String> }

#[derive(Default)]
struct Scramble { seen: HashMap<String, VecDeque<(Instant, u64, String)>> }
const MANY: usize = 12;
const WITHIN: Duration = Duration::from_secs(60);

/// The program's own group, when it was started as an app. The desktop itself has none.
pub fn group_of(pid: i32) -> Option<String> {
    let g = fs::read_to_string(format!("/proc/{pid}/cgroup")).ok()?;
    let g = g.lines().find_map(|l| l.strip_prefix("0::"))?;
    (g.starts_with("/user.slice/") && g.contains("/app.slice/") && (g.ends_with(".scope") || g.ends_with(".service")) && !g.contains("..")).then(|| g.to_string())
}

/// 8 is pure noise, which is what an encrypted file looks like.
pub fn noise(d: &[u8]) -> f64 {
    let mut n = [0u32; 256];
    d.iter().for_each(|b| n[*b as usize] += 1);
    n.iter().filter(|&&c| c > 0).map(|&c| { let p = c as f64 / d.len() as f64; -p * p.log2() }).sum()
}

/// Files that are packed on purpose say so at the start.
fn says_what_it_is(d: &[u8]) -> bool {
    const TOPS: &[&[u8]] = &[b"PK", b"7z\xbc\xaf", b"Rar!", b"\x1f\x8b", b"\xfd7zXZ", b"BZh", b"\x28\xb5\x2f\xfd", b"\x04\x22\x4d\x18", b"\xff\xd8\xff", b"\x89PNG", b"GIF8", b"RIFF", b"ID3", b"\xff\xfb", b"\xff\xf3", b"\xff\xf1", b"\xff\xf9",
        b"OggS", b"fLaC", b"\x1a\x45\xdf\xa3", b"II", b"MM", b"8BPS", b"%PDF", b"\xd0\xcf\x11\xe0", b"MZ", b"\x7fELF", b"FORM", b"\x00\x00\x01\xba", b"\x00\x00\x01\xb3", b"G@", b"\x06\x0e\x2b\x34", b"SQLite", b"Salted__", b"age-", b"wOF", b"FLV", b"\xff\x0a", b"FUJIFILM"];
    const BOXES: &[&[u8]] = &[b"ftyp", b"moov", b"mdat", b"wide", b"free", b"skip", b"RED1", b"RED2", b"JXL ", b"jP  "];
    TOPS.iter().any(|t| d.starts_with(t)) || d.get(4..8).map_or(false, |b| BOXES.contains(&b))
}
const PERSONAL: &[&str] = &["jpg", "jpeg", "png", "gif", "webp", "heic", "tif", "tiff", "psd", "psb", "ai", "raw", "arw", "cr2", "cr3", "nef", "dng", "mp4", "mov", "mkv", "avi", "mxf", "wav", "mp3", "aac", "m4a", "flac", "prproj", "drp", "aep",
    "doc", "docx", "xls", "xlsx", "ppt", "pptx", "odt", "ods", "pdf", "txt", "rtf", "csv", "zip", "srt", "json", "html"];

/// A photo or document that is suddenly noise.
fn scrambled(path: &Path, rewritten: bool, d: &[u8]) -> bool {
    if d.len() < 4096 || says_what_it_is(d) || noise(d) < 7.7 { return false; }
    let name = path.file_name().unwrap_or_default().to_string_lossy().to_lowercase();
    rewritten || name.split('.').skip(1).any(|e| PERSONAL.contains(&e))
}

impl Scramble {
    fn saw(&mut self, c: &Core, pid: i32, path: &Path, m: &fs::Metadata, d: &[u8]) -> Option<Hit> {
        let inside = c.places.roots.iter().find_map(|r| path.strip_prefix(r).ok())?;
        if inside.components().any(|p| p.as_os_str().to_string_lossy().starts_with('.')) { return None; }
        let old = m.created().ok().and_then(|t| t.elapsed().ok()).map_or(false, |e| e > Duration::from_secs(120));
        if !scrambled(path, old, d) { return None; }
        let group = group_of(pid);
        let key = group.clone().unwrap_or_else(|| format!("pid {pid}"));
        let now = Instant::now();
        self.seen.retain(|_, v| { while v.front().map_or(false, |x| now - x.0 > WITHIN) { v.pop_front(); } !v.is_empty() });
        let v = self.seen.entry(key.clone()).or_default();
        if v.iter().any(|x| x.1 == m.ino()) { return None; }
        v.push_back((now, m.ino(), path.to_string_lossy().into_owned()));
        if v.len() < MANY { return None; }
        let files = self.seen.remove(&key)?.into_iter().map(|x| x.2).collect();
        let name = fs::read_to_string(format!("/proc/{pid}/comm")).unwrap_or_default().trim().to_string();
        Some(Hit { group, pid, name, files })
    }
}

fn children(pid: i32) -> Vec<i32> {
    let mut parents: Vec<(i32, i32)> = vec![];
    for e in fs::read_dir("/proc").into_iter().flatten().flatten() {
        let Some(p) = e.file_name().to_str().and_then(|s| s.parse::<i32>().ok()) else { continue };
        let s = fs::read_to_string(format!("/proc/{p}/stat")).unwrap_or_default();
        // The name in brackets can hold anything, so count from its end.
        if let Some(pp) = s.rsplit(") ").next().and_then(|r| r.split(' ').nth(1)).and_then(|x| x.parse().ok()) { parents.push((p, pp)); }
    }
    let mut out: Vec<i32> = vec![pid];
    let mut at = 0;
    while at < out.len() {
        for (p, pp) in &parents { if *pp == out[at] && !out.contains(p) { out.push(*p); } }
        at += 1;
    }
    out
}

pub enum Do { Pause, Resume, End }

/// Holds, lets go or ends a program with everything it started.
pub fn control(group: Option<&str>, pid: i32, uid: u32, what: Do) {
    if let Some(g) = group {
        let dir = PathBuf::from(format!("/sys/fs/cgroup{g}"));
        let _ = match what {
            Do::Pause => fs::write(dir.join("cgroup.freeze"), "1"),
            Do::Resume => fs::write(dir.join("cgroup.freeze"), "0"),
            Do::End => fs::write(dir.join("cgroup.kill"), "1"),
        };
        return;
    }
    let sig = match what { Do::Pause => libc::SIGSTOP, Do::Resume => libc::SIGCONT, Do::End => libc::SIGKILL };
    for p in children(pid) {
        if fs::metadata(format!("/proc/{p}")).map_or(false, |m| m.uid() == uid) { unsafe { libc::kill(p, sig); } }
    }
}

/// Looks through everything once, quietly.
pub fn walk(core: &Core, each: &mut dyn FnMut(&File) -> bool) {
    let mut stack: Vec<(PathBuf, u64)> = core.places.roots.iter().filter_map(|r| Some((r.clone(), fs::symlink_metadata(r).ok()?.dev()))).collect();
    // A stick is a folder below the media root with a drive of its own.
    for m in &core.places.media {
        for e in fs::read_dir(m).into_iter().flatten().flatten() { if let Ok(s) = fs::symlink_metadata(e.path()) { stack.push((e.path(), s.dev())); } }
    }
    let mut seen = HashSet::new();
    while let Some((dir, dev)) = stack.pop() {
        if !seen.insert(dir.clone()) { continue; }
        for e in fs::read_dir(&dir).into_iter().flatten().flatten() {
            let Ok(m) = fs::symlink_metadata(e.path()) else { continue };
            if m.dev() != dev { continue; } // the shared drive is checked on the PC it is in, and when something runs
            if m.is_dir() { stack.push((e.path(), dev)); continue; }
            if !m.is_file() || m.uid() != core.places.uid || m.len() < 16 { continue; }
            let Ok(f) = crate::sys::open(&e.path(), libc::O_RDONLY | libc::O_NONBLOCK, 0) else { continue };
            let mut top = [0u8; 8];
            if f.read_at(&mut top, 0).ok().and_then(|n| kind_of(&top[..n])).is_some() && !each(&f) { return; }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn junk(n: usize) -> Vec<u8> { let mut x = 88172645463325252u64; (0..n).map(|_| { x ^= x << 13; x ^= x >> 7; x ^= x << 17; (x >> 24) as u8 }).collect() }
    #[test]
    fn tells_scrambled_from_packed() {
        let j = junk(4096);
        assert!(noise(&j) > 7.9);
        assert!(scrambled(Path::new("/h/cat.jpg.locked"), false, &j));
        assert!(scrambled(Path::new("/h/cat"), true, &j));
        assert!(!scrambled(Path::new("/h/level1.pak"), false, &j));
        let mut z = j.clone();
        z[..2].copy_from_slice(b"PK");
        assert!(!scrambled(Path::new("/h/a.zip"), true, &z));
        z[..8].copy_from_slice(b"\0\0\0\x20ftyp");
        assert!(!scrambled(Path::new("/h/a.mp4"), true, &z));
        assert!(!scrambled(Path::new("/h/a.txt"), true, &[b'a'; 4096]));
    }
}
