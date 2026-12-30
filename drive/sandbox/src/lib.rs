//! Starts the worker with as little power as Windows can give it: no access to the person's files,
//! no new programs, nothing but the internet and the folders it is given.
#![cfg(windows)]
use anyhow::{Context, Result, bail};
use std::{
    ffi::{OsStr, c_void},
    fs::File,
    os::windows::{ffi::OsStrExt, io::FromRawHandle},
    path::Path,
};
use windows::{
    Win32::{
        Foundation::{
            CloseHandle, HANDLE, HANDLE_FLAG_INHERIT, HLOCAL, LocalFree, SetHandleInformation,
            WAIT_OBJECT_0,
        },
        Security::{
            ACL,
            Authorization::*,
            CreateWellKnownSid, DACL_SECURITY_INFORMATION, FreeSid,
            Isolation::{
                CreateAppContainerProfile, DeleteAppContainerProfile,
                DeriveAppContainerSidFromAppContainerName,
            },
            PSECURITY_DESCRIPTOR, PSID, SECURITY_ATTRIBUTES, SECURITY_CAPABILITIES,
            SID_AND_ATTRIBUTES, SUB_CONTAINERS_AND_OBJECTS_INHERIT, WELL_KNOWN_SID_TYPE,
            WinCapabilityInternetClientServerSid, WinCapabilityInternetClientSid,
            WinCapabilityPrivateNetworkClientServerSid,
        },
        Storage::FileSystem::{
            DELETE, FILE_DELETE_CHILD, FILE_GENERIC_EXECUTE, FILE_GENERIC_READ, FILE_GENERIC_WRITE,
        },
        System::{JobObjects::*, Pipes::CreatePipe, Threading::*},
    },
    core::{HRESULT, PCWSTR, PWSTR, w},
};

const NAME: PCWSTR = w!("BMCPlus.Share.Worker");

fn wide(s: impl AsRef<OsStr>) -> Vec<u16> {
    s.as_ref().encode_wide().chain([0]).collect()
}

struct Sid(PSID);
impl Drop for Sid {
    fn drop(&mut self) {
        // SAFETY: made by the app container calls, which say to free it this way.
        unsafe { FreeSid(self.0) };
    }
}

/// The worker's own identity in Windows. Made once for each Windows account.
fn identity() -> Result<Sid> {
    // SAFETY: plain calls with constant strings.
    unsafe {
        match CreateAppContainerProfile(
            NAME,
            w!("BMC+ Share"),
            w!("The part of BMC+ Share that talks to the laptops"),
            None,
        ) {
            Ok(s) => Ok(Sid(s)),
            Err(e) if e.code() == HRESULT::from_win32(183) => {
                Ok(Sid(DeriveAppContainerSidFromAppContainerName(NAME)?))
            }
            Err(e) => Err(e).context("the sandbox"),
        }
    }
}

/// Takes the identity out of Windows again. Folders keep a line about an identity that is no more.
pub fn forget() {
    // SAFETY: a constant name.
    let _ = unsafe { DeleteAppContainerProfile(NAME) };
}

fn known(kind: WELL_KNOWN_SID_TYPE) -> Result<Vec<u8>> {
    let mut b = vec![0u8; 68];
    let mut n = 68;
    // SAFETY: the buffer is as long as said, and long enough for any SID.
    unsafe { CreateWellKnownSid(kind, None, Some(PSID(b.as_mut_ptr().cast())), &mut n)? };
    Ok(b)
}

/// Lets the worker, and only it besides who already could, use one folder. False on a drive that has
/// no owners or permissions, which is how most are sold (exFAT).
pub fn allow(folder: &Path) -> Result<bool> {
    let id = identity()?;
    let name = wide(folder);
    // SAFETY: every pointer lives until the calls are done; what Windows allocates is freed.
    unsafe {
        let mut old: *mut ACL = std::ptr::null_mut();
        let mut sd = PSECURITY_DESCRIPTOR::default();
        let r = GetNamedSecurityInfoW(
            PCWSTR(name.as_ptr()),
            SE_FILE_OBJECT,
            DACL_SECURITY_INFORMATION,
            None,
            None,
            Some(&mut old),
            None,
            &mut sd,
        );
        if r.0 != 0 {
            bail!("reading the folder's permissions: {}", r.0);
        }
        let rights = FILE_GENERIC_READ
            | FILE_GENERIC_WRITE
            | FILE_GENERIC_EXECUTE
            | DELETE
            | FILE_DELETE_CHILD;
        let one = EXPLICIT_ACCESS_W {
            grfAccessPermissions: rights.0,
            grfAccessMode: SET_ACCESS,
            grfInheritance: SUB_CONTAINERS_AND_OBJECTS_INHERIT,
            Trustee: TRUSTEE_W {
                TrusteeForm: TRUSTEE_IS_SID,
                TrusteeType: TRUSTEE_IS_UNKNOWN,
                ptstrName: PWSTR(id.0.0.cast()),
                ..Default::default()
            },
        };
        let mut new: *mut ACL = std::ptr::null_mut();
        let r = SetEntriesInAclW(Some(&[one]), Some(old), &mut new);
        let done = if r.0 == 0 {
            SetNamedSecurityInfoW(
                PCWSTR(name.as_ptr()),
                SE_FILE_OBJECT,
                DACL_SECURITY_INFORMATION,
                None,
                None,
                Some(new),
                None,
            )
        } else {
            r
        };
        LocalFree(Some(HLOCAL(new.cast())));
        LocalFree(Some(HLOCAL(sd.0)));
        match done.0 {
            0 => {}
            1 | 50 | 1336 | 1338 => return Ok(false),
            e => bail!("letting the worker into the folder: {e}"),
        }
    }
    // A drive without permissions may also just say yes and forget.
    Ok(has_permissions(folder))
}

fn has_permissions(folder: &Path) -> bool {
    use windows::Win32::Storage::FileSystem::{GetVolumeInformationW, GetVolumePathNameW};
    let name = wide(folder);
    let mut root = [0u16; 300];
    let mut flags = 0;
    // SAFETY: buffers are as long as their slices say.
    unsafe {
        GetVolumePathNameW(PCWSTR(name.as_ptr()), &mut root).is_ok()
            && GetVolumeInformationW(
                PCWSTR(root.as_ptr()),
                None,
                None,
                None,
                Some(&mut flags),
                None,
            )
            .is_ok()
            && flags & 8 != 0
    }
}

pub struct Worker {
    process: HANDLE,
    /// Closing it ends the worker, also when this program is killed.
    job: HANDLE,
    pub to: File,
    pub from: File,
}
// SAFETY: handles can be used from any thread.
unsafe impl Send for Worker {}
// SAFETY: as above; nothing here changes after the start.
unsafe impl Sync for Worker {}

impl Worker {
    pub fn wait(&self) -> bool {
        // SAFETY: the handle is ours until drop.
        unsafe { WaitForSingleObject(self.process, INFINITE) == WAIT_OBJECT_0 }
    }
    /// Why it ended, for the log.
    pub fn code(&self) -> u32 {
        let mut c = 0;
        // SAFETY: the handle is ours until drop.
        let _ = unsafe { GetExitCodeProcess(self.process, &mut c) };
        c
    }
    pub fn end(&self) {
        // SAFETY: the handle is ours until drop.
        let _ = unsafe { TerminateJobObject(self.job, 1) };
    }
}
impl Drop for Worker {
    fn drop(&mut self) {
        // SAFETY: ours, and not used again.
        unsafe {
            let _ = CloseHandle(self.job);
            let _ = CloseHandle(self.process);
        }
    }
}

struct Closing(HANDLE);
impl Drop for Closing {
    fn drop(&mut self) {
        // SAFETY: ours, and not used again.
        let _ = unsafe { CloseHandle(self.0) };
    }
}

fn pipe(theirs_reads: bool) -> Result<(File, Closing)> {
    let (mut r, mut w) = (HANDLE::default(), HANDLE::default());
    let sa = SECURITY_ATTRIBUTES {
        nLength: size_of::<SECURITY_ATTRIBUTES>() as u32,
        bInheritHandle: true.into(),
        ..Default::default()
    };
    // SAFETY: fresh handles, each given one owner.
    unsafe {
        CreatePipe(&mut r, &mut w, Some(&sa), 0)?;
        let (ours, theirs) = if theirs_reads { (w, r) } else { (r, w) };
        SetHandleInformation(ours, HANDLE_FLAG_INHERIT.0, Default::default())?;
        Ok((File::from_raw_handle(ours.0), Closing(theirs)))
    }
}

/// Starts `exe` in an app container: only the internet and the folders `allow` named. On a drive
/// without permissions it can use the rest of that drive too, but still nothing else on this PC.
pub fn start(exe: &Path, args: &str, env: &[(&str, String)]) -> Result<Worker> {
    let (to, stdin) = pipe(true)?;
    let (from, stdout) = pipe(false)?;
    let app = wide(exe);
    let mut line = wide(format!("\"{}\" {args}", exe.display()));
    let system = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
    // Not the person's own settings, names or keys: only what Windows itself needs.
    let mut block = String::new();
    // An app container won't start without this one, and gets its own folder in its place.
    let local = std::env::var("LOCALAPPDATA").unwrap_or_default();
    for (k, v) in [
        ("LOCALAPPDATA", local),
        ("SystemRoot", system.clone()),
        ("windir", system.clone()),
        ("PATH", format!(r"{system}\System32")),
    ]
    .iter()
    .map(|(k, v)| (*k, v))
    .chain(env.iter().map(|(k, v)| (*k, v)))
    {
        block += &format!("{k}={v}\0");
    }
    let block: Vec<u16> = block.encode_utf16().chain([0]).collect();
    let dir = wide(format!(r"{system}\System32"));

    let id = identity()?;
    let caps = [
        known(WinCapabilityInternetClientSid)?,
        known(WinCapabilityInternetClientServerSid)?,
        known(WinCapabilityPrivateNetworkClientServerSid)?,
    ];
    let mut caps: Vec<SID_AND_ATTRIBUTES> = caps
        .iter()
        .map(|c| SID_AND_ATTRIBUTES {
            Sid: PSID(c.as_ptr() as *mut c_void),
            Attributes: 4,
        })
        .collect();
    let sc = SECURITY_CAPABILITIES {
        AppContainerSid: id.0,
        Capabilities: caps.as_mut_ptr(),
        CapabilityCount: caps.len() as u32,
        Reserved: 0,
    };
    let handles = [stdin.0, stdout.0];
    let no_children = 1u32; // PROCESS_CREATION_CHILD_PROCESS_RESTRICTED

    // SAFETY: the attribute list, everything it points at, and the strings live past CreateProcess.
    unsafe {
        let mut n = 0;
        let _ = InitializeProcThreadAttributeList(None, 3, None, &mut n);
        let mut list = vec![0u64; n / 8 + 1];
        let list = LPPROC_THREAD_ATTRIBUTE_LIST(list.as_mut_ptr().cast());
        InitializeProcThreadAttributeList(Some(list), 3, None, &mut n)?;
        UpdateProcThreadAttribute(
            list,
            0,
            PROC_THREAD_ATTRIBUTE_HANDLE_LIST as usize,
            Some(handles.as_ptr().cast()),
            size_of_val(&handles),
            None,
            None,
        )?;
        UpdateProcThreadAttribute(
            list,
            0,
            PROC_THREAD_ATTRIBUTE_CHILD_PROCESS_POLICY as usize,
            Some((&raw const no_children).cast()),
            4,
            None,
            None,
        )?;
        UpdateProcThreadAttribute(
            list,
            0,
            PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES as usize,
            Some((&raw const sc).cast()),
            size_of_val(&sc),
            None,
            None,
        )?;
        let si = STARTUPINFOEXW {
            StartupInfo: STARTUPINFOW {
                cb: size_of::<STARTUPINFOEXW>() as u32,
                dwFlags: STARTF_USESTDHANDLES,
                hStdInput: stdin.0,
                hStdOutput: stdout.0,
                ..Default::default()
            },
            lpAttributeList: list,
        };
        let mut pi = PROCESS_INFORMATION::default();
        let flags = EXTENDED_STARTUPINFO_PRESENT
            | CREATE_UNICODE_ENVIRONMENT
            | DETACHED_PROCESS // a console is a second program, which this one may not start
            | CREATE_SUSPENDED;
        let made = CreateProcessW(
            PCWSTR(app.as_ptr()),
            Some(PWSTR(line.as_mut_ptr())),
            None,
            None,
            true,
            flags,
            Some(block.as_ptr().cast()),
            PCWSTR(dir.as_ptr()),
            &si.StartupInfo,
            &mut pi,
        );
        DeleteProcThreadAttributeList(list);
        made.context("starting the worker")?;
        let thread = Closing(pi.hThread);
        let job = CreateJobObjectW(None, None)?;
        let w = Worker {
            process: pi.hProcess,
            job,
            to,
            from,
        };
        let ready = (|| {
            let mut l = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
            l.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
                | JOB_OBJECT_LIMIT_ACTIVE_PROCESS
                | JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION;
            l.BasicLimitInformation.ActiveProcessLimit = 1;
            SetInformationJobObject(
                job,
                JobObjectExtendedLimitInformation,
                (&raw const l).cast(),
                size_of_val(&l) as u32,
            )?;
            // No clipboard, no other windows, no logging off.
            let ui = JOBOBJECT_BASIC_UI_RESTRICTIONS {
                UIRestrictionsClass: JOB_OBJECT_UILIMIT(0xff),
            };
            SetInformationJobObject(
                job,
                JobObjectBasicUIRestrictions,
                (&raw const ui).cast(),
                size_of_val(&ui) as u32,
            )?;
            AssignProcessToJobObject(job, w.process)?;
            if ResumeThread(thread.0) == u32::MAX {
                Err(windows::core::Error::from_thread())
            } else {
                Ok(())
            }
        })();
        if let Err(e) = ready {
            let _ = TerminateProcess(w.process, 1);
            return Err(e).context("closing the sandbox");
        }
        Ok(w)
    }
}
