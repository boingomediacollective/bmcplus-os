//! The parts that differ between Windows and the computers this is tested on.
use anyhow::Result;
use serde::Serialize;
use std::{fs::File, path::Path};

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Disk {
    /// "E:\"
    pub path: String,
    pub name: String,
    pub total: u64,
    pub free: u64,
    pub shared: bool,
    pub backup: bool,
}

fn disk(path: String, name: String) -> Option<Disk> {
    let p = Path::new(&path);
    let s = fs4::statvfs(p).ok()?;
    let has = |f: &str, m: &str| p.join(f).join(m).is_file();
    Some(Disk {
        shared: has(bmc_drive_core::store::FOLDER, "System/drive.json"),
        backup: has(bmc_drive_core::backup::FOLDER, "backup.json"),
        // To the nearest 100 MB, so the window isn't redrawn for every byte.
        total: s.total_space(),
        free: s.available_space() / 100_000_000 * 100_000_000,
        path,
        name,
    })
}

#[cfg(not(windows))]
mod here {
    use super::*;
    use std::process::{Child, Command, Stdio};

    pub struct Running {
        pub to: File,
        child: Child,
    }
    impl Drop for Running {
        fn drop(&mut self) {
            let _ = self.child.kill();
            let _ = self.child.wait();
        }
    }
    pub fn start(_: &[&Path]) -> Result<(Running, File)> {
        use std::os::fd::OwnedFd;
        let mut child = Command::new(std::env::current_exe()?).arg("--worker").stdin(Stdio::piped()).stdout(Stdio::piped()).spawn()?;
        let (to, from) = (child.stdin.take().map(OwnedFd::from), child.stdout.take().map(OwnedFd::from));
        let (Some(to), Some(from)) = (to, from) else { anyhow::bail!("no pipes") };
        Ok((Running { to: to.into(), child }, from.into()))
    }
    /// Folders in a folder stand in for drives.
    pub fn disks() -> Vec<Disk> {
        let Some(all) = std::env::var_os("BMC_DISKS").and_then(|d| std::fs::read_dir(d).ok()) else { return vec![] };
        let mut v: Vec<Disk> = all.flatten().filter_map(|e| disk(e.path().to_str()?.into(), e.file_name().into_string().ok()?)).collect();
        v.sort_by(|a, b| a.path.cmp(&b.path));
        v
    }
    pub fn awake(_: bool) {}
    pub fn at_start(_: Option<bool>) -> Result<bool> {
        Ok(false)
    }
    pub fn open(_: &Path) -> Result<()> {
        Ok(())
    }
}

#[cfg(windows)]
mod here {
    use super::*;
    use bmc_sandbox::{self as sandbox, Kind, Worker};
    use anyhow::Context;
    use std::os::windows::ffi::OsStrExt;
    use windows::{
        Win32::{
            Foundation::{ERROR_FILE_NOT_FOUND, HWND},
            Storage::FileSystem::{GetDriveTypeW, GetLogicalDrives, GetVolumeInformationW},
            System::{Power::*, Registry::*},
            UI::{Shell::ShellExecuteW, WindowsAndMessaging::SW_SHOWNORMAL},
        },
        core::{PCWSTR, w},
    };

    pub struct Running {
        pub to: File,
        worker: Worker,
    }
    impl Drop for Running {
        fn drop(&mut self) {
            self.worker.end();
        }
    }

    pub fn start(folders: &[&Path]) -> Result<(Running, File)> {
        let mut kind = Kind::Container;
        for f in folders {
            if !sandbox::allow(f)? {
                kind = Kind::Stripped;
            }
        }
        let mut env = vec![];
        if let Ok(l) = std::env::var("BMC_DRIVE_LOG") {
            env.push(("BMC_DRIVE_LOG", l));
        }
        let w = sandbox::start(kind, &std::env::current_exe()?, "--worker", &env)?;
        let from = w.from.try_clone()?;
        Ok((Running { to: w.to.try_clone()?, worker: w }, from))
    }

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain([0]).collect()
    }

    /// Every drive with a letter but the one Windows is on. DVD and network drives don't count.
    pub fn disks() -> Vec<Disk> {
        let system = std::env::var("SystemDrive").unwrap_or_else(|_| "C:".into()).to_uppercase();
        // SAFETY: takes nothing.
        let all = unsafe { GetLogicalDrives() };
        ('A'..='Z')
            .enumerate()
            .filter(|(i, c)| all & (1 << i) != 0 && !system.starts_with(*c))
            .filter_map(|(_, c)| {
                let path = format!(r"{c}:\");
                let w = wide(&path);
                let mut name = [0u16; 260];
                // SAFETY: the string ends in a zero and the buffer knows its length.
                unsafe {
                    if !matches!(GetDriveTypeW(PCWSTR(w.as_ptr())), 2 | 3) {
                        return None;
                    }
                    GetVolumeInformationW(PCWSTR(w.as_ptr()), Some(&mut name), None, None, None, None).ok()?;
                }
                let n = name.iter().position(|c| *c == 0).unwrap_or(0);
                let name = String::from_utf16_lossy(&name[..n]);
                disk(path, if name.is_empty() { "Drive".into() } else { name })
            })
            .collect()
    }

    /// Holds for the thread that asks, so always call it from the same one.
    pub fn awake(on: bool) {
        // SAFETY: only sets a flag.
        unsafe { SetThreadExecutionState(if on { ES_CONTINUOUS | ES_SYSTEM_REQUIRED } else { ES_CONTINUOUS }) };
    }

    const RUN: PCWSTR = w!(r"Software\Microsoft\Windows\CurrentVersion\Run");
    const NAME: PCWSTR = w!("BMC+ Share");
    /// Is it opened when this person signs in to Windows? With a value, sets that.
    pub fn at_start(set: Option<bool>) -> Result<bool> {
        let exe = std::env::current_exe()?;
        set.map_or_else(|| at_start_now(None), |on| at_start_now(Some((&exe, on))))
    }
    pub fn at_start_as(exe: &Path, on: bool) -> Result<bool> {
        at_start_now(Some((exe, on)))
    }
    fn at_start_now(set: Option<(&Path, bool)>) -> Result<bool> {
        // SAFETY: strings end in zero, and the value's length is right.
        unsafe {
            match set {
                Some((exe, true)) => {
                    let line: Vec<u16> = [u16::from(b'"')].into_iter().chain(exe.as_os_str().encode_wide()).chain(wide("\" --quiet")).collect();
                    RegSetKeyValueW(HKEY_CURRENT_USER, RUN, NAME, REG_SZ.0, Some(line.as_ptr().cast()), (line.len() * 2) as u32).ok().context("Windows didn’t allow it")?;
                }
                Some((_, false)) => {
                    let r = RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN, NAME);
                    if r != ERROR_FILE_NOT_FOUND {
                        r.ok().context("Windows didn’t allow it")?;
                    }
                }
                None => {}
            }
            Ok(RegGetValueW(HKEY_CURRENT_USER, RUN, NAME, RRF_RT_REG_SZ, None, None, None).is_ok())
        }
    }

    pub fn open(p: &Path) -> Result<()> {
        let w: Vec<u16> = p.as_os_str().encode_wide().chain([0]).collect();
        // SAFETY: opens a folder in Explorer; the string ends in zero.
        unsafe { ShellExecuteW(None::<HWND>, w!("explore"), PCWSTR(w.as_ptr()), None, None, SW_SHOWNORMAL) };
        Ok(())
    }
}
pub use here::*;
