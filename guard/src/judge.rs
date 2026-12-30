//! Decides about one file. It runs in a process of its own that has no rights at all: files from the internet are read
//! here, so if one ever finds a mistake in this code, there is nothing it could reach.

use crate::list::{List, What};
use crate::model::Model;
use crate::{features, pe};
use serde_json::{json, Value};
use sha2::Digest;
use std::fs::File;
use std::io;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::os::unix::fs::FileExt;
use std::path::Path;
use std::process::{Child, Command, Stdio};
use std::os::unix::process::CommandExt;
use std::time::{Duration, Instant};

/// The model reads the whole file at once, so bigger ones only go through the list.
const MOST: u64 = 128 << 20;
/// Bigger files aren't looked at: reading them would take minutes, and harmful files are small.
const HUGE: u64 = 2 << 30;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Kind { Windows, Linux, Script, Pdf, Office, Archive }

pub fn kind_of(top: &[u8]) -> Option<Kind> {
    Some(match top {
        [b'M', b'Z', ..] => Kind::Windows,
        [0x7f, b'E', b'L', b'F', ..] => Kind::Linux,
        [b'#', b'!', ..] => Kind::Script,
        [b'%', b'P', b'D', b'F', ..] => Kind::Pdf,
        [0xd0, 0xcf, 0x11, 0xe0, ..] => Kind::Office,
        [b'P', b'K', 3, 4, ..] => Kind::Archive,
        [b'X', b'5', b'O', b'!', ..] => Kind::Script, // the harmless test file every virus scanner knows
        _ => return None,
    })
}

#[derive(Clone, Debug, PartialEq)]
pub struct Verdict {
    /// "fine", "known" (on the list), "looks" (the model is sure), "odd" (the model isn't sure) or "unread"
    pub word: String,
    pub what: String, // Trojan, Ransomware ...
    pub score: f64,
    pub sha: String,
}
impl Verdict {
    pub fn unread() -> Verdict { Verdict { word: "unread".into(), what: String::new(), score: 0., sha: String::new() } }
}

/// From where on the model's answer counts. See docs/guard.md for how these were picked.
pub const SURE: f64 = 0.999;
pub const ODD: f64 = 0.95;

pub struct Judge { pub list: Option<List>, pub model: Option<Model> }

pub fn hex(b: &[u8]) -> String { b.iter().map(|x| format!("{x:02x}")).collect() }

impl Judge {
    pub fn load(list: &Path, model: &Path) -> Judge {
        Judge { list: List::open(list).ok(), model: std::fs::read_to_string(model).ok().and_then(|t| Model::parse(&t)).filter(|m| m.features == features::DIM) }
    }

    pub fn file(&self, f: &File, with_model: bool) -> io::Result<Verdict> {
        let size = f.metadata()?.len();
        let mut v = Verdict { word: "fine".into(), what: String::new(), score: 0., sha: String::new() };
        let mut top = [0u8; 68];
        let n = f.read_at(&mut top, 0)?;
        let Some(kind) = kind_of(&top[..n]).filter(|_| size <= HUGE) else { return Ok(v) };

        let (mut md, mut s1, mut s2) = (md5::Md5::new(), sha1::Sha1::new(), sha2::Sha256::new());
        let keep = kind == Kind::Windows && size <= MOST;
        let mut all = Vec::with_capacity(if keep { size as usize } else { 0 });
        let mut buf = vec![0u8; 1 << 17];
        let mut at = 0;
        while at < size {
            let n = f.read_at(&mut buf, at)?;
            if n == 0 { break; }
            md.update(&buf[..n]);
            s1.update(&buf[..n]);
            s2.update(&buf[..n]);
            if keep && at < MOST { all.extend_from_slice(&buf[..n]); }
            at += n as u64;
        }
        let (md, s1, s2) = (md.finalize(), s1.finalize(), s2.finalize());
        v.sha = hex(&s2);
        if top.starts_with(b"X5O!P%@AP[4\\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*") {
            v.word = "known".into();
            v.what = "Test".into();
            return Ok(v);
        }
        if let Some(l) = &self.list {
            for h in [&md[..], &s1[..], &s2[..]] {
                match l.look(What::File, at, h) {
                    Err(()) => return Ok(v),
                    Ok(Some(what)) => { v.word = "known".into(); v.what = what.into(); return Ok(v); }
                    Ok(None) => {}
                }
            }
            if keep {
                if let Some(what) = self.parts(l, &all) { v.word = "known".into(); v.what = what.into(); return Ok(v); }
            }
        }
        if let (true, true, Some(m)) = (keep, with_model, &self.model) {
            let (numbers, windows) = features::of(&all);
            if windows {
                v.score = m.score(&numbers);
                v.word = if v.score >= SURE { "looks" } else if v.score >= ODD { "odd" } else { "fine" }.into();
            }
        }
        Ok(v)
    }

    fn parts(&self, l: &List, d: &[u8]) -> Option<&'static str> {
        let nt = pe::u32_at(d, 60)? as usize;
        if d.get(nt..nt + 4)? != b"PE\0\0" { return None; }
        let (n, at) = (pe::u16_at(d, nt + 6)? as usize, nt + 24 + pe::u16_at(d, nt + 20)? as usize);
        for i in 0..n.min(96) {
            let (size, from) = (pe::u32_at(d, at + i * 40 + 16)? as usize, pe::u32_at(d, at + i * 40 + 20)? as usize);
            let Some(b) = d.get(from..from.saturating_add(size)).filter(|b| !b.is_empty()) else { continue };
            for h in [md5::Md5::digest(b).to_vec(), sha1::Sha1::digest(b).to_vec(), sha2::Sha256::digest(b).to_vec()] {
                if let Ok(Some(w)) = l.look(What::Part, size as u64, &h) { return Some(w); }
            }
        }
        None
    }
}

// ---- The process without rights

pub fn send(sock: RawFd, text: &[u8], fd: Option<RawFd>) -> io::Result<()> {
    let mut iov = libc::iovec { iov_base: text.as_ptr() as *mut _, iov_len: text.len() };
    let mut room = [0u64; 4];
    unsafe {
        let mut m: libc::msghdr = std::mem::zeroed();
        m.msg_iov = &mut iov;
        m.msg_iovlen = 1;
        if let Some(fd) = fd {
            m.msg_control = room.as_mut_ptr() as *mut _;
            m.msg_controllen = libc::CMSG_SPACE(4) as _;
            let c = libc::CMSG_FIRSTHDR(&m);
            (*c).cmsg_level = libc::SOL_SOCKET;
            (*c).cmsg_type = libc::SCM_RIGHTS;
            (*c).cmsg_len = libc::CMSG_LEN(4) as _;
            std::ptr::copy_nonoverlapping(&fd as *const _ as *const u8, libc::CMSG_DATA(c), 4);
        }
        if libc::sendmsg(sock, &m, libc::MSG_NOSIGNAL) != text.len() as isize { return Err(io::Error::last_os_error()); }
    }
    Ok(())
}
/// Text, and the open file that came with it. No text at all means the other side is gone.
pub fn receive(sock: RawFd, most: usize) -> io::Result<(Vec<u8>, Option<OwnedFd>)> {
    let mut buf = vec![0u8; most];
    let mut iov = libc::iovec { iov_base: buf.as_mut_ptr() as *mut _, iov_len: most };
    let mut room = [0u64; 8];
    unsafe {
        let mut m: libc::msghdr = std::mem::zeroed();
        m.msg_iov = &mut iov;
        m.msg_iovlen = 1;
        m.msg_control = room.as_mut_ptr() as *mut _;
        m.msg_controllen = std::mem::size_of_val(&room) as _;
        let n = libc::recvmsg(sock, &mut m, libc::MSG_CMSG_CLOEXEC);
        if n < 0 { return Err(io::Error::last_os_error()); }
        buf.truncate(n as usize);
        let mut got = None;
        let mut c = libc::CMSG_FIRSTHDR(&m);
        while !c.is_null() {
            if (*c).cmsg_level == libc::SOL_SOCKET && (*c).cmsg_type == libc::SCM_RIGHTS {
                let many = ((*c).cmsg_len as usize - libc::CMSG_LEN(0) as usize) / 4;
                for i in 0..many {
                    let mut fd: RawFd = -1;
                    std::ptr::copy_nonoverlapping(libc::CMSG_DATA(c).add(i * 4), &mut fd as *mut _ as *mut u8, 4);
                    got = Some(OwnedFd::from_raw_fd(fd)); // an extra one is closed by this
                }
            }
            c = libc::CMSG_NXTHDR(&m, c);
        }
        Ok((buf, got))
    }
}

/// What the process may still ask the kernel for once it has loaded its files. Everything else ends it.
fn close_the_door() -> io::Result<()> {
    use libc::*;
    let allowed = [SYS_read, SYS_pread64, SYS_recvmsg, SYS_sendmsg, SYS_write, SYS_close, SYS_fstat, SYS_statx, SYS_mmap, SYS_munmap, SYS_mremap, SYS_mprotect, SYS_madvise,
        SYS_brk, SYS_futex, SYS_sched_yield, SYS_clock_gettime, SYS_getrandom, SYS_rt_sigreturn, SYS_rt_sigprocmask, SYS_sigaltstack, SYS_exit, SYS_exit_group];
    let stmt = |code: u32, k: u32| sock_filter { code: code as u16, jt: 0, jf: 0, k };
    let mut p = vec![
        stmt(BPF_LD | BPF_W | BPF_ABS, 4),
        sock_filter { code: (BPF_JMP | BPF_JEQ | BPF_K) as u16, jt: 1, jf: 0, k: 0xc000_003e }, // 64-bit PC
        stmt(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        stmt(BPF_LD | BPF_W | BPF_ABS, 0),
    ];
    for (i, s) in allowed.iter().enumerate() {
        p.push(sock_filter { code: (BPF_JMP | BPF_JEQ | BPF_K) as u16, jt: (allowed.len() - i) as u8, jf: 0, k: *s as u32 });
    }
    p.push(stmt(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS));
    p.push(stmt(BPF_RET | BPF_K, SECCOMP_RET_ALLOW));
    let prog = sock_fprog { len: p.len() as u16, filter: p.as_mut_ptr() };
    unsafe {
        if prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0 || prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &prog as *const _) != 0 { return Err(io::Error::last_os_error()); }
    }
    Ok(())
}

/// "bmc-guard judge LIST MODEL", started by Worker below. Its standard input is the socket.
pub fn serve(list: &Path, model: &Path) -> io::Result<()> {
    let judge = Judge::load(list, model);
    features::warm();
    close_the_door()?;
    loop {
        let (text, file) = receive(0, 64)?;
        let Some(file) = file.filter(|_| !text.is_empty()) else { return Ok(()) };
        let v = judge.file(&File::from(file), text == b"model").unwrap_or_else(|_| Verdict::unread());
        let line = json!({"word": v.word, "what": v.what, "score": v.score, "sha": v.sha}).to_string();
        send(0, line.as_bytes(), None)?;
    }
}

/// The side with rights: hands over open files, gets answers. Starts the process when needed and ends it when idle.
pub struct Worker { used: Instant, child: Option<(Child, OwnedFd)>, list: String, model: String, gentle: bool, user: u32 }

impl Worker {
    pub fn new(list: &str, model: &str, gentle: bool, user: u32) -> Worker { Worker { used: Instant::now(), child: None, list: list.into(), model: model.into(), gentle, user } }

    pub fn use_list(&mut self, path: &str) { if self.list != path { self.stop(); self.list = path.into(); } }
    pub fn rest(&mut self, after: Duration) { if self.used.elapsed() > after { self.stop(); } }
    pub fn stop(&mut self) {
        if let Some((mut c, _)) = self.child.take() {
            let _ = c.kill();
            let _ = c.wait();
        }
    }

    fn start(&mut self) -> io::Result<RawFd> {
        if let Some((_, s)) = &self.child { return Ok(s.as_raw_fd()); }
        let mut pair = [0; 2];
        if unsafe { libc::socketpair(libc::AF_UNIX, libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC, 0, pair.as_mut_ptr()) } != 0 { return Err(io::Error::last_os_error()); }
        let (ours, theirs) = unsafe { (OwnedFd::from_raw_fd(pair[0]), OwnedFd::from_raw_fd(pair[1])) };
        let mut c = Command::new("/proc/self/exe");
        c.arg("judge").arg(&self.list).arg(&self.model).stdin(Stdio::from(theirs)).stdout(Stdio::null()).env_clear().current_dir("/");
        let (gentle, user) = (self.gentle, self.user);
        unsafe {
            c.pre_exec(move || {
                let limit = |what, n| { let r = libc::rlimit { rlim_cur: n, rlim_max: n }; libc::setrlimit(what, &r) };
                limit(libc::RLIMIT_CORE, 0);
                limit(libc::RLIMIT_FSIZE, 0);
                limit(libc::RLIMIT_AS, 768 << 20);
                libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL);
                if gentle {
                    let p = libc::sched_param { sched_priority: 0 };
                    libc::sched_setscheduler(0, libc::SCHED_IDLE, &p);
                    libc::syscall(libc::SYS_ioprio_set, 1, 0, 3 << 13);
                }
                if libc::getuid() == 0 && (libc::setgroups(0, std::ptr::null()) != 0 || libc::setresgid(user, user, user) != 0 || libc::setresuid(user, user, user) != 0) { return Err(io::Error::last_os_error()); }
                Ok(())
            });
        }
        let child = c.spawn()?;
        let fd = ours.as_raw_fd();
        self.child = Some((child, ours));
        Ok(fd)
    }

    pub fn ask(&mut self, file: &File, with_model: bool, most: Duration) -> Verdict {
        // A device or a pipe could keep us waiting forever.
        if !file.metadata().map_or(false, |m| m.is_file()) { return Verdict::unread(); }
        let answer = (|| -> Option<Verdict> {
            let sock = self.start().ok()?;
            send(sock, if with_model { b"model" } else { b"list" }, Some(file.as_raw_fd())).ok()?;
            let mut p = libc::pollfd { fd: sock, events: libc::POLLIN, revents: 0 };
            if unsafe { libc::poll(&mut p, 1, most.as_millis() as i32) } != 1 { return None; }
            let (text, _) = receive(sock, 1024).ok()?;
            let v: Value = serde_json::from_slice(&text).ok()?;
            let s = |k: &str| v[k].as_str().unwrap_or("").to_string();
            Some(Verdict { word: s("word"), what: s("what"), score: v["score"].as_f64()?, sha: s("sha") })
        })();
        self.used = Instant::now();
        answer.unwrap_or_else(|| { self.stop(); Verdict::unread() })
    }
}
impl Drop for Worker { fn drop(&mut self) { self.stop(); } }
