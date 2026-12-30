//! One file that puts itself in place: a copy in the person's own programs, a Start menu entry and a
//! line in "Installed apps". Nothing here needs an administrator.
use crate::platform;
use anyhow::{Context, Result};
use std::{
    fs, io,
    os::windows::ffi::OsStrExt,
    path::{Path, PathBuf},
    time::Duration,
};
use windows::{
    Win32::{
        System::{
            Com::{CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx, IPersistFile},
            Registry::*,
        },
        UI::{
            Shell::{IShellLinkW, ShellLink},
            WindowsAndMessaging::{IDOK, MB_ICONERROR, MB_ICONINFORMATION, MB_OKCANCEL, MESSAGEBOX_STYLE, MessageBoxW},
        },
    },
    core::{HSTRING, Interface, PCWSTR, w},
};

const REMOVE: PCWSTR = w!(r"Software\Microsoft\Windows\CurrentVersion\Uninstall\BMC+ Share");

pub fn ask(text: &str) -> bool {
    // SAFETY: strings that end in zero.
    unsafe { MessageBoxW(None, &HSTRING::from(text), w!("BMC+ Share"), MB_OKCANCEL | MB_ICONINFORMATION) == IDOK }
}
pub fn sorry(text: &str) {
    // SAFETY: as above.
    unsafe { MessageBoxW(None, &HSTRING::from(text), w!("BMC+ Share"), MESSAGEBOX_STYLE(0) | MB_ICONERROR) };
}

fn known(var: &str) -> Result<PathBuf> {
    std::env::var_os(var).map(PathBuf::from).filter(|p| p.is_absolute()).with_context(|| format!("Windows didn’t say where {var} is"))
}
pub fn settings() -> Result<PathBuf> {
    Ok(known("LOCALAPPDATA")?.join("BMC+ Share"))
}
fn place() -> Result<PathBuf> {
    Ok(known("LOCALAPPDATA")?.join("Programs").join("BMC+ Share").join("BMC+ Share.exe"))
}
fn shortcut() -> Result<PathBuf> {
    Ok(known("APPDATA")?.join(r"Microsoft\Windows\Start Menu\Programs\BMC+ Share.lnk"))
}

pub fn installed() -> bool {
    let same = || Some(fs::canonicalize(std::env::current_exe().ok()?).ok()? == fs::canonicalize(place().ok()?).ok()?);
    same().unwrap_or(false)
}

/// Copies this file into place. An older one must have stopped before.
pub fn install() -> Result<PathBuf> {
    let to = place()?;
    let first = !to.exists();
    fs::create_dir_all(to.parent().context("no folder")?)?;
    let mut tries = 0;
    loop {
        match fs::copy(std::env::current_exe()?, &to) {
            Ok(_) => break,
            // The old one takes a moment to let go.
            Err(_) if tries < 40 => std::thread::sleep(Duration::from_millis(250)),
            Err(e) => return Err(e).context("The program couldn’t be copied into place"),
        }
        tries += 1;
    }
    link(&to)?;
    let exe = to.display().to_string();
    for (k, v) in [
        (w!("DisplayName"), "BMC+ Share".to_string()),
        (w!("DisplayVersion"), env!("CARGO_PKG_VERSION").into()),
        (w!("Publisher"), "BMC+".into()),
        (w!("DisplayIcon"), exe.clone()),
        (w!("UninstallString"), format!("\"{exe}\" --uninstall")),
    ] {
        let v: Vec<u16> = v.encode_utf16().chain([0]).collect();
        // SAFETY: the value ends in zero and its length is right.
        unsafe { RegSetKeyValueW(HKEY_CURRENT_USER, REMOVE, k, REG_SZ.0, Some(v.as_ptr().cast()), (v.len() * 2) as u32).ok()? };
    }
    if first {
        platform::at_start_as(&to, true)?;
    }
    Ok(to)
}

fn link(exe: &Path) -> Result<()> {
    let wide = |p: &Path| -> Vec<u16> { p.as_os_str().encode_wide().chain([0]).collect() };
    let (exe, at) = (wide(exe), wide(&shortcut()?));
    // SAFETY: plain COM calls on this thread with strings that end in zero.
    unsafe {
        let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        let l: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
        l.SetPath(PCWSTR(exe.as_ptr()))?;
        l.SetDescription(w!("Shares a drive with your bmcOS laptops"))?;
        l.cast::<IPersistFile>()?.Save(PCWSTR(at.as_ptr()), true)?;
    }
    Ok(())
}

/// Takes the program away. The shared drive and everything on it stays as it is.
pub fn uninstall() -> Result<()> {
    let _ = platform::at_start(Some(false));
    let _ = fs::remove_file(shortcut()?);
    bmc_sandbox::forget();
    // SAFETY: a constant name.
    unsafe {
        let _ = RegDeleteKeyW(HKEY_CURRENT_USER, REMOVE);
    }
    match fs::remove_dir_all(settings()?) {
        Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e.into()),
        _ => {}
    }
    // A running program can't delete itself; it steps aside into the temporary files, which Windows clears now and then.
    let me = place()?;
    let old = std::env::temp_dir().join(format!("bmc-share-old-{}.exe", std::process::id()));
    if fs::rename(&me, &old).is_ok() {
        let _ = fs::remove_dir(me.parent().context("no folder")?);
        let w: Vec<u16> = old.as_os_str().encode_wide().chain([0]).collect();
        use windows::Win32::Storage::FileSystem::{MOVEFILE_DELAY_UNTIL_REBOOT, MoveFileExW};
        // SAFETY: the name ends in zero.
        let _ = unsafe { MoveFileExW(PCWSTR(w.as_ptr()), None, MOVEFILE_DELAY_UNTIL_REBOOT) };
    }
    Ok(())
}
