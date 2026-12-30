//! The few kernel calls that Rust's own library doesn't have.

use std::ffi::CString;
use std::fs::File;
use std::io;
use std::os::fd::{AsRawFd, FromRawFd, RawFd};
use std::os::unix::ffi::OsStrExt;
use std::path::{Component, Path, PathBuf};

fn c(s: &std::ffi::OsStr) -> io::Result<CString> { CString::new(s.as_bytes()).map_err(|_| io::ErrorKind::InvalidInput.into()) }
fn ok(r: i64) -> io::Result<i64> { if r < 0 { Err(io::Error::last_os_error()) } else { Ok(r) } }

/// Opens a path that must not pass through any link, so nobody can point root at another file.
pub fn open(path: &Path, flags: i32, mode: u32) -> io::Result<File> {
    if !path.is_absolute() || path.components().any(|p| p == Component::ParentDir) { return Err(io::ErrorKind::InvalidInput.into()); }
    #[repr(C)]
    struct How { flags: u64, mode: u64, resolve: u64 }
    let how = How { flags: (flags | libc::O_CLOEXEC) as u64, mode: mode as u64, resolve: 0x04 | 0x02 }; // no links, not even /proc's
    let p = c(path.as_os_str())?;
    let fd = ok(unsafe { libc::syscall(libc::SYS_openat2, libc::AT_FDCWD, p.as_ptr(), &how, std::mem::size_of::<How>()) })?;
    Ok(unsafe { File::from_raw_fd(fd as RawFd) })
}
pub fn open_dir(path: &Path) -> io::Result<File> { open(path, libc::O_PATH | libc::O_DIRECTORY, 0) }

pub fn stat_in(dir: &File, name: &std::ffi::OsStr) -> io::Result<libc::stat> {
    let n = c(name)?;
    let mut s = unsafe { std::mem::zeroed() };
    ok(unsafe { libc::fstatat(dir.as_raw_fd(), n.as_ptr(), &mut s, libc::AT_SYMLINK_NOFOLLOW) } as i64)?;
    Ok(s)
}
pub fn unlink_in(dir: &File, name: &std::ffi::OsStr) -> io::Result<()> {
    let n = c(name)?;
    ok(unsafe { libc::unlinkat(dir.as_raw_fd(), n.as_ptr(), 0) } as i64).map(|_| ())
}
pub fn create_in(dir: &File, name: &std::ffi::OsStr) -> io::Result<File> {
    let n = c(name)?;
    let fd = ok(unsafe { libc::openat(dir.as_raw_fd(), n.as_ptr(), libc::O_CREAT | libc::O_EXCL | libc::O_WRONLY | libc::O_NOFOLLOW | libc::O_CLOEXEC, 0o600) } as i64)?;
    Ok(unsafe { File::from_raw_fd(fd as RawFd) })
}

/// Where an open file is now. Follows it when it is renamed.
pub fn path_of(fd: RawFd) -> Option<PathBuf> {
    let p = std::fs::read_link(format!("/proc/self/fd/{fd}")).ok()?;
    (p.is_absolute() && !p.as_os_str().as_bytes().ends_with(b" (deleted)")).then_some(p)
}

pub struct Notes { fd: File, buf: Vec<u64> }
pub struct Note { pub file: Option<File>, pub pid: i32, raw: RawFd }

impl Notes {
    pub fn new(asks: bool) -> io::Result<Notes> {
        let class = if asks { libc::FAN_CLASS_CONTENT } else { libc::FAN_CLASS_NOTIF };
        let fd = ok(unsafe { libc::fanotify_init(class | libc::FAN_CLOEXEC | libc::FAN_UNLIMITED_QUEUE | libc::FAN_UNLIMITED_MARKS, (libc::O_RDONLY | libc::O_LARGEFILE | libc::O_CLOEXEC | libc::O_NONBLOCK) as u32) } as i64)?;
        Ok(Notes { fd: unsafe { File::from_raw_fd(fd as RawFd) }, buf: vec![0; 1024] })
    }
    pub fn raw(&self) -> RawFd { self.fd.as_raw_fd() }
    /// Everything on the drive that holds this path.
    pub fn mark(fd: RawFd, path: &Path, what: u64) -> io::Result<()> {
        let p = c(path.as_os_str())?;
        ok(unsafe { libc::fanotify_mark(fd, libc::FAN_MARK_ADD | libc::FAN_MARK_FILESYSTEM, what, libc::AT_FDCWD, p.as_ptr()) } as i64).map(|_| ())
    }
    /// Waits for the next few.
    pub fn read(&mut self) -> io::Result<Vec<Note>> {
        let n = loop {
            let r = unsafe { libc::read(self.fd.as_raw_fd(), self.buf.as_mut_ptr() as *mut _, self.buf.len() * 8) };
            if r >= 0 { break r as usize; }
            let e = io::Error::last_os_error();
            // One file that can't be opened makes the whole read fail with its own error; the next read carries on.
            if !matches!(e.raw_os_error(), Some(libc::EBADF | libc::EINVAL | libc::EFAULT)) {
                if e.kind() != io::ErrorKind::Interrupted { std::thread::sleep(std::time::Duration::from_millis(5)); }
                continue;
            }
            return Err(e);
        };
        let mut out = vec![];
        let size = std::mem::size_of::<libc::fanotify_event_metadata>();
        let mut at = 0;
        while at + size <= n {
            let m = unsafe { std::ptr::read_unaligned((self.buf.as_ptr() as *const u8).add(at) as *const libc::fanotify_event_metadata) };
            if (m.event_len as usize) < size { break; }
            at += m.event_len as usize;
            out.push(Note { file: (m.fd >= 0).then(|| unsafe { File::from_raw_fd(m.fd) }), pid: m.pid, raw: m.fd });
        }
        Ok(out)
    }
    pub fn answer(fd: RawFd, note: Note, allow: bool) {
        if note.raw < 0 { return; }
        let r = libc::fanotify_response { fd: note.raw, response: if allow { libc::FAN_ALLOW } else { libc::FAN_DENY } };
        unsafe { libc::write(fd, &r as *const _ as *const _, std::mem::size_of_val(&r)) };
    }
}

/// Who is on the other end of a local socket.
pub fn peer(sock: RawFd) -> Option<u32> {
    let mut c = libc::ucred { pid: 0, uid: u32::MAX, gid: 0 };
    let mut n = std::mem::size_of_val(&c) as libc::socklen_t;
    (unsafe { libc::getsockopt(sock, libc::SOL_SOCKET, libc::SO_PEERCRED, &mut c as *mut _ as *mut _, &mut n) } == 0).then_some(c.uid)
}
