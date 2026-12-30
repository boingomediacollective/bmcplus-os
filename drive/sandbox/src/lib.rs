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
            CreateRestrictedToken, CreateWellKnownSid, DACL_SECURITY_INFORMATION,
            DISABLE_MAX_PRIVILEGE, FreeSid, GetTokenInformation,
            Isolation::{CreateAppContainerProfile, DeriveAppContainerSidFromAppContainerName},
            PSECURITY_DESCRIPTOR, PSID, SECURITY_ATTRIBUTES, SECURITY_CAPABILITIES,
            SID_AND_ATTRIBUTES, SUB_CONTAINERS_AND_OBJECTS_INHERIT, SetTokenInformation,
            TOKEN_ALL_ACCESS, TOKEN_DEFAULT_DACL, TOKEN_GROUPS, TOKEN_USER, TokenDefaultDacl,
            TokenGroups, TokenUser, WELL_KNOWN_SID_TYPE, WinBuiltinAdministratorsSid,
            WinBuiltinUsersSid, WinCapabilityInternetClientServerSid,
            WinCapabilityInternetClientSid, WinCapabilityPrivateNetworkClientServerSid,
            WinRestrictedCodeSid, WinWorldSid,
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

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Kind {
    /// An app container: only the internet and the folders `allow` named.
    Container,
    /// For drives without permissions, which app containers can't use: a stripped token that has no
    /// right to the person's own files, settings or programs.
    Stripped,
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

/// The token for `Kind::Stripped`. Allowed is only what is open to everyone on this PC.
fn stripped() -> Result<Closing> {
    fn info(
        t: HANDLE,
        what: windows::Win32::Security::TOKEN_INFORMATION_CLASS,
    ) -> Result<Vec<u64>> {
        let mut n = 0;
        // SAFETY: the first call only asks for the size; the buffer is that long and aligned for any of these.
        unsafe {
            let _ = GetTokenInformation(t, what, None, 0, &mut n);
            let mut b = vec![0u64; n as usize / 8 + 1];
            GetTokenInformation(t, what, Some(b.as_mut_ptr().cast()), n, &mut n)?;
            Ok(b)
        }
    }
    // SAFETY: every SID and buffer lives until the last call that uses it.
    unsafe {
        let mut me = HANDLE::default();
        OpenProcessToken(GetCurrentProcess(), TOKEN_ALL_ACCESS, &mut me)?;
        let me = Closing(me);
        let (user, groups) = (info(me.0, TokenUser)?, info(me.0, TokenGroups)?);
        let user = (*user.as_ptr().cast::<TOKEN_USER>()).User;
        let g = &*groups.as_ptr().cast::<TOKEN_GROUPS>();
        let groups = std::slice::from_raw_parts(g.Groups.as_ptr(), g.GroupCount as usize);
        let logon = groups
            .iter()
            .find(|g| g.Attributes & 0xC000_0000 == 0xC000_0000)
            .map(|g| g.Sid);
        let (everyone, users, restricted, admins) = (
            known(WinWorldSid)?,
            known(WinBuiltinUsersSid)?,
            known(WinRestrictedCodeSid)?,
            known(WinBuiltinAdministratorsSid)?,
        );
        let sid = |b: &Vec<u8>| SID_AND_ATTRIBUTES {
            Sid: PSID(b.as_ptr() as *mut c_void),
            Attributes: 0,
        };
        let deny = [
            SID_AND_ATTRIBUTES {
                Sid: user.Sid,
                Attributes: 0,
            },
            sid(&admins),
        ];
        let mut only = vec![sid(&everyone), sid(&users), sid(&restricted)];
        only.extend(logon.map(|s| SID_AND_ATTRIBUTES {
            Sid: s,
            Attributes: 0,
        }));
        let mut t = HANDLE::default();
        CreateRestrictedToken(
            me.0,
            DISABLE_MAX_PRIVILEGE,
            Some(&deny),
            None,
            Some(&only),
            &mut t,
        )?;
        let t = Closing(t);
        // It must still be able to open its own threads and events.
        let own: Vec<EXPLICIT_ACCESS_W> = logon
            .into_iter()
            .chain([PSID(restricted.as_ptr() as *mut c_void), user.Sid])
            .map(|s| EXPLICIT_ACCESS_W {
                grfAccessPermissions: 0x1000_0000, // everything, on its own objects
                grfAccessMode: SET_ACCESS,
                Trustee: TRUSTEE_W {
                    TrusteeForm: TRUSTEE_IS_SID,
                    ptstrName: PWSTR(s.0.cast()),
                    ..Default::default()
                },
                ..Default::default()
            })
            .collect();
        let mut acl: *mut ACL = std::ptr::null_mut();
        let r = SetEntriesInAclW(Some(&own), None, &mut acl);
        if r.0 != 0 {
            bail!("the worker's own permissions: {}", r.0);
        }
        let d = TOKEN_DEFAULT_DACL { DefaultDacl: acl };
        let r = SetTokenInformation(
            t.0,
            TokenDefaultDacl,
            (&raw const d).cast(),
            size_of::<TOKEN_DEFAULT_DACL>() as u32,
        );
        LocalFree(Some(HLOCAL(acl.cast())));
        r?;
        Ok(t)
    }
}

pub fn start(kind: Kind, exe: &Path, args: &str, env: &[(&str, String)]) -> Result<Worker> {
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

    let id = (kind == Kind::Container).then(identity).transpose()?;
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
        AppContainerSid: id.as_ref().map_or(PSID::default(), |i| i.0),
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
        if id.is_some() {
            UpdateProcThreadAttribute(
                list,
                0,
                PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES as usize,
                Some((&raw const sc).cast()),
                size_of_val(&sc),
                None,
                None,
            )?;
        }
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
        let token = (kind == Kind::Stripped).then(stripped).transpose()?;
        let (app, line, block, dir) = (
            PCWSTR(app.as_ptr()),
            Some(PWSTR(line.as_mut_ptr())),
            Some(block.as_ptr().cast()),
            PCWSTR(dir.as_ptr()),
        );
        let made = match &token {
            Some(t) => CreateProcessAsUserW(
                Some(t.0),
                app,
                line,
                None,
                None,
                true,
                flags,
                block,
                dir,
                &si.StartupInfo,
                &mut pi,
            ),
            None => CreateProcessW(
                app,
                line,
                None,
                None,
                true,
                flags,
                block,
                dir,
                &si.StartupInfo,
                &mut pi,
            ),
        };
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

/// Tests: who may use the screen this program runs on.
pub fn screen() -> String {
    use windows::Win32::{Security::PSECURITY_DESCRIPTOR, System::StationsAndDesktops::*};
    let mut out = String::new();
    // SAFETY: handles from Windows itself; what it allocates is only read.
    unsafe {
        let d = GetThreadDesktop(GetCurrentThreadId())
            .map(|d| HANDLE(d.0))
            .unwrap_or_default();
        let s = GetProcessWindowStation()
            .map(|d| HANDLE(d.0))
            .unwrap_or_default();
        for h in [s, d] {
            let mut name = [0u16; 128];
            let _ =
                GetUserObjectInformationW(h, UOI_NAME, Some(name.as_mut_ptr().cast()), 256, None);
            let mut sd = PSECURITY_DESCRIPTOR::default();
            let r = GetSecurityInfo(
                h,
                SE_WINDOW_OBJECT,
                DACL_SECURITY_INFORMATION,
                None,
                None,
                None,
                None,
                Some(&mut sd),
            );
            let mut text = PWSTR::null();
            let _ = ConvertSecurityDescriptorToStringSecurityDescriptorW(
                sd,
                SDDL_REVISION_1,
                DACL_SECURITY_INFORMATION,
                &mut text,
                None,
            );
            out += &format!(
                "{} {:?} {}\n",
                String::from_utf16_lossy(&name).trim_end_matches('\0'),
                r,
                if text.is_null() {
                    String::new()
                } else {
                    text.to_string().unwrap_or_default()
                }
            );
        }
    }
    out
}
