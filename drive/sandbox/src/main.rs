//! Tests only: what can the sandbox really do? Starts itself with `--peek` in the sandbox and
//! prints what worked.   bmc-sandbox SHARED_FOLDER QUESTION…
#[cfg(not(windows))]
fn main() {}
#[cfg(windows)]
fn main() -> anyhow::Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args[0] == "--peek" {
        peek::peek()
    } else {
        peek::try_sandbox(args[0].as_ref(), &args[1..])
    }
}
#[cfg(windows)]
mod peek {
    use anyhow::Result;
    use bmc_sandbox::{self as sandbox};
    use std::{
        io::{BufRead, BufReader, Write},
        net::{TcpStream, ToSocketAddrs, UdpSocket},
        path::Path,
        time::Duration,
    };

    fn name(at: &str) -> std::io::Result<()> {
        use std::os::windows::{fs::OpenOptionsExt, io::AsRawHandle};
        use windows::Win32::{Foundation::HANDLE, Storage::FileSystem::*};
        let f = std::fs::OpenOptions::new()
            .read(true)
            .custom_flags(FILE_FLAG_BACKUP_SEMANTICS.0)
            .open(at)?;
        let mut said = vec![];
        for how in [0, 8, 1, 2, 4] {
            let mut b = [0u16; 500];
            // SAFETY: the handle is open and the buffer as long as its slice says.
            let n = unsafe {
                GetFinalPathNameByHandleW(
                    HANDLE(f.as_raw_handle()),
                    &mut b,
                    GETFINALPATHNAMEBYHANDLE_FLAGS(how),
                )
            } as usize;
            said.push(if n == 0 {
                format!("{how}: {}", std::io::Error::last_os_error())
            } else {
                format!("{how}: {}", String::from_utf16_lossy(&b[..n]))
            });
        }
        Err(std::io::Error::other(said.join("; ")))
    }

    /// Lines of "what path"; answers "what path yes|no".
    pub fn peek() -> Result<()> {
        for l in std::io::stdin().lines() {
            let l = l?;
            let (what, at) = l.split_once(' ').unwrap_or((&l, ""));
            let r = match what {
                "read" => std::fs::read(at).map(|_| ()),
                "list" => std::fs::read_dir(at).map(|_| ()),
                "write" => std::fs::write(at, "peek"),
                "delete" => std::fs::remove_file(at),
                "run" => std::process::Command::new(at).arg("/?").spawn().map(|_| ()),
                "net" => at
                    .to_socket_addrs()
                    .and_then(|mut a| {
                        TcpStream::connect_timeout(
                            &a.next().ok_or(std::io::ErrorKind::NotFound)?,
                            Duration::from_secs(5),
                        )
                    })
                    .map(|_| ()),
                #[cfg(feature = "web")]
                "web" => reqwest::blocking::get(at)
                    .map(|_| ())
                    .map_err(|e| std::io::Error::other(format!("{e:?}"))),
                // Windows' own name for something open, which cap-std asks for.
                "name" => name(at),
                "udp" => UdpSocket::bind("0.0.0.0:0")
                    .and_then(|s| s.send_to(b"x", at))
                    .map(|_| ()),
                // Not reached if Windows' window library won't even load.
                "window" => {
                    // SAFETY: takes nothing.
                    unsafe { windows::Win32::UI::WindowsAndMessaging::GetDesktopWindow() };
                    Ok(())
                }
                _ => continue,
            };
            println!(
                "{what} {at} {}",
                match r {
                    Ok(()) => "yes".into(),
                    Err(e) => format!("no ({e})"),
                }
            );
        }
        Ok(())
    }

    pub fn try_sandbox(shared: &Path, what: &[String]) -> Result<()> {
        println!("permissions {}", sandbox::allow(shared)?);
        let w = sandbox::start(&std::env::current_exe()?, "--peek", &[])?;
        let (mut to, from) = (w.to.try_clone()?, BufReader::new(w.from.try_clone()?));
        let (what, all) = (what.to_vec(), what.len());
        let t = std::thread::spawn(move || {
            for l in what {
                let _ = writeln!(to, "{l}");
            }
        });
        let mut n = 0;
        for l in from.lines() {
            println!("  {}", l?);
            n += 1;
            if n == all {
                break;
            }
        }
        let _ = t.join();
        if n < all {
            w.wait();
            println!("  ended with {:#x}", w.code());
        }
        w.end();
        Ok(())
    }
}
