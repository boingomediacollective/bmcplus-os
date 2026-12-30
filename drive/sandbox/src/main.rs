//! Tests only: what can the sandbox really do? Starts itself with `--peek` in each kind of sandbox and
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
    use bmc_sandbox::{self as sandbox, Kind};
    use std::{
        io::{BufRead, BufReader, Write},
        net::{TcpStream, ToSocketAddrs, UdpSocket},
        path::Path,
        time::Duration,
    };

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
        println!(
            "{}permissions {}",
            sandbox::screen(),
            sandbox::allow(shared)?
        );
        for kind in [Kind::Container, Kind::Stripped] {
            println!("{kind:?}");
            let w = match sandbox::start(kind, &std::env::current_exe()?, "--peek", &[]) {
                Ok(w) => w,
                Err(e) => {
                    println!("failed {e:#}");
                    continue;
                }
            };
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
        }
        Ok(())
    }
}
