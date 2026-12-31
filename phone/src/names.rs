//! Names that come from another device, made safe, and files that are only there once they are whole.

use std::ffi::CString;
use std::fs::{self, File, OpenOptions};
use std::io;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

pub fn random(n: usize) -> String {
    let mut b = vec![0u8; n];
    // The kernel's own source; without it nothing here may go on.
    assert_eq!(unsafe { libc::getrandom(b.as_mut_ptr().cast(), n, 0) }, n as isize);
    hex(&b)
}
pub fn hex(b: &[u8]) -> String { b.iter().map(|x| format!("{x:02x}")).collect() }

/// Characters that can't be seen, or that turn the writing around so "gpj.exe" reads as "exe.jpg".
fn sly(c: char) -> bool { c.is_control() || matches!(c, '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2060}'..='\u{2069}' | '\u{feff}') }

/// Words to show, such as a phone's name.
pub fn shown(s: &str, most: usize) -> String { s.chars().filter(|c| !sly(*c)).take(most).collect::<String>().trim().to_string() }

fn plain(part: &str) -> String {
    let s: String = part.chars().filter(|c| !sly(*c)).map(|c| if c == ':' { '-' } else { c }).collect();
    let s = s.trim().trim_end_matches(['.', ' ']);
    let s = if let Some(rest) = s.strip_prefix('.') { format!("_{rest}") } else { s.to_string() };
    if s.is_empty() { return "File".into(); }
    if s.len() <= 180 { return s; }
    // Keep the ending, so the file still opens.
    let end = s.rfind('.').filter(|i| s.len() - i <= 12).map_or("", |i| &s[i..]);
    let mut cut = 180 - end.len();
    while !s.is_char_boundary(cut) { cut -= 1; }
    format!("{}{end}", &s[..cut])
}

/// "Trip/day 1/a.jpg" as folders and a file, with nothing that leads elsewhere.
pub fn parts(name: &str) -> Vec<String> {
    let v: Vec<&str> = name.split(['/', '\\']).filter(|p| !p.trim().is_empty() && !matches!(p.trim(), "." | "..")).collect();
    let v = if v.len() > 12 { v[v.len() - 1..].to_vec() } else { v };
    if v.is_empty() { vec!["File".into()] } else { v.into_iter().map(plain).collect() }
}

/// "a.jpg", then "a (2).jpg" and so on.
pub fn nth(name: &str, n: u32) -> String {
    if n < 2 { return name.into(); }
    match name.rfind('.').filter(|i| *i > 0) { Some(i) => format!("{} ({n}){}", &name[..i], &name[i..]), None => format!("{name} ({n})") }
}

/// A folder of our own making, never one that was there: that could be a link to somewhere else.
pub fn new_folder(at: &Path, name: &str) -> io::Result<PathBuf> {
    for n in 1..1000 {
        let p = at.join(if n < 2 { name.to_string() } else { format!("{name} ({n})") });
        match fs::create_dir(&p) { Ok(()) => return Ok(p), Err(e) if e.kind() == io::ErrorKind::AlreadyExists => {} Err(e) => return Err(e) }
    }
    Err(io::ErrorKind::AlreadyExists.into())
}

/// A file on its way in. It goes away by itself unless `keep` gives it its name.
pub struct Part { pub file: Option<File>, at: PathBuf, folder: PathBuf }

impl Part {
    pub fn new(folder: &Path) -> io::Result<Part> {
        let at = folder.join(format!(".{}.part", random(8)));
        let file = OpenOptions::new().write(true).create_new(true).mode(0o644).custom_flags(libc::O_NOFOLLOW).open(&at)?;
        Ok(Part { file: Some(file), at, folder: folder.into() })
    }
    pub fn keep(self, name: &str) -> io::Result<PathBuf> {
        for n in 1..1000 {
            let to = self.folder.join(nth(name, n));
            match rename_new(&self.at, &to) { Ok(()) => return Ok(to), Err(e) if e.kind() == io::ErrorKind::AlreadyExists => {} Err(e) => return Err(e) }
        }
        Err(io::ErrorKind::AlreadyExists.into())
    }
}
impl Drop for Part { fn drop(&mut self) { let _ = fs::remove_file(&self.at); } }

fn rename_new(from: &Path, to: &Path) -> io::Result<()> {
    let c = |p: &Path| CString::new(p.as_os_str().as_bytes()).map_err(|_| io::Error::from(io::ErrorKind::InvalidInput));
    let (a, b) = (c(from)?, c(to)?);
    if unsafe { libc::renameat2(libc::AT_FDCWD, a.as_ptr(), libc::AT_FDCWD, b.as_ptr(), libc::RENAME_NOREPLACE) } == 0 { return Ok(()); }
    let e = io::Error::last_os_error();
    // Some file systems on USB sticks don't know "only if it isn't there".
    if !matches!(e.raw_os_error(), Some(libc::EINVAL | libc::ENOSYS | libc::EOPNOTSUPP)) { return Err(e); }
    if to.symlink_metadata().is_ok() { return Err(io::ErrorKind::AlreadyExists.into()); }
    fs::rename(from, to)
}

pub fn room(at: &Path) -> Option<u64> {
    let p = CString::new(at.as_os_str().as_bytes()).ok()?;
    let mut s: libc::statvfs = unsafe { std::mem::zeroed() };
    (unsafe { libc::statvfs(p.as_ptr(), &mut s) } == 0).then(|| s.f_bavail as u64 * s.f_frsize as u64)
}

pub fn kind(name: &str) -> &'static str {
    match name.rsplit('.').next().unwrap_or("").to_lowercase().as_str() {
        "jpg" | "jpeg" => "image/jpeg", "png" => "image/png", "gif" => "image/gif", "webp" => "image/webp", "heic" => "image/heic", "svg" => "image/svg+xml", "bmp" => "image/bmp", "tif" | "tiff" => "image/tiff",
        "mp4" | "m4v" => "video/mp4", "mov" => "video/quicktime", "mkv" => "video/x-matroska", "webm" => "video/webm", "avi" => "video/x-msvideo",
        "mp3" => "audio/mpeg", "m4a" => "audio/mp4", "wav" => "audio/wav", "flac" => "audio/flac", "ogg" | "opus" => "audio/ogg",
        "pdf" => "application/pdf", "zip" => "application/zip", "apk" => "application/vnd.android.package-archive", "txt" | "md" => "text/plain", "csv" => "text/csv",
        _ => "application/octet-stream",
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn names_lead_nowhere() {
        assert_eq!(parts("../../etc/passwd"), ["etc", "passwd"]);
        assert_eq!(parts("/abs/a.jpg"), ["abs", "a.jpg"]);
        assert_eq!(parts("C:\\x\\..\\y.png"), ["C-", "x", "y.png"]);
        assert_eq!(parts(".bashrc"), ["_bashrc"]);
        assert_eq!(parts("..."), ["File"]);
        assert_eq!(parts(" . / .. /"), ["File"]);
        assert_eq!(parts("photo\u{202e}gpj.exe\n\0"), ["photogpj.exe"]);
        assert_eq!(parts(&"a/".repeat(50)), ["a"]);
        let long = parts(&format!("{}.jpeg", "é".repeat(300)));
        assert!(long[0].len() <= 180 && long[0].ends_with(".jpeg"));
        assert!(parts("a/b/c").iter().all(|p| !p.contains('/')));
    }
    #[test]
    fn whole_files_only_and_never_over_another() {
        let d = std::env::temp_dir().join(format!("bmcphone{}", random(4)));
        fs::create_dir(&d).unwrap();
        fs::write(d.join("a.jpg"), "mine").unwrap();
        std::os::unix::fs::symlink("/etc/passwd", d.join("a (2).jpg")).unwrap();
        let mut p = Part::new(&d).unwrap();
        io::Write::write_all(p.file.as_mut().unwrap(), b"new").unwrap();
        assert_eq!(p.keep("a.jpg").unwrap(), d.join("a (3).jpg"));
        assert_eq!(fs::read(d.join("a.jpg")).unwrap(), b"mine");
        drop(Part::new(&d).unwrap());
        assert_eq!(fs::read_dir(&d).unwrap().count(), 3);
        std::os::unix::fs::symlink("/tmp", d.join("Trip")).unwrap();
        assert_eq!(new_folder(&d, "Trip").unwrap(), d.join("Trip (2)"));
        fs::remove_dir_all(d).unwrap();
    }
}
