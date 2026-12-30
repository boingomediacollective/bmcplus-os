//! Tests only: what can the sandbox really do? Starts itself with `--peek` in the sandbox and
//! prints what worked.   bmc-sandbox SHARED_FOLDER QUESTION…
#[cfg(not(windows))]
fn main() {}
#[cfg(windows)]
fn main() -> anyhow::Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args[0] == "--peek" {
        peek::peek()
    } else if args[0] == "--tests" {
        peek::tests(args[1].as_ref(), args[2].as_ref())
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

    /// Every kind of step the store takes, through cap-std.
    #[cfg(feature = "web")]
    fn cap(at: &str) -> std::io::Result<()> {
        let at_step = |n: u8, e: std::io::Error| std::io::Error::other(format!("step {n}: {e}"));
        let d = cap_std::fs::Dir::open_ambient_dir(at, cap_std::ambient_authority())
            .map_err(|e| at_step(1, e))?;
        winx::file::given(&d.try_clone()?.into_std_file(), Path::new(at))?;
        d.create_dir("one").map_err(|e| at_step(2, e))?;
        d.write("one/a", "x").map_err(|e| at_step(3, e))?;
        d.rename("one", &d, "two").map_err(|e| at_step(4, e))?;
        let inside = d.open_dir("two").map_err(|e| at_step(5, e))?;
        assert_eq!(inside.read_dir(".").map_err(|e| at_step(6, e))?.count(), 1);
        assert!(
            d.symlink_metadata("two/a")
                .map_err(|e| at_step(7, e))?
                .is_file()
        );
        inside.remove_file("a").map_err(|e| at_step(8, e))?;
        drop(inside);
        d.remove_dir("two")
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
                #[cfg(feature = "web")]
                "cap" => cap(at),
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

    /// Runs a program of `cargo test` inside, with `folder` as the only place it can write.
    pub fn tests(exe: &Path, folder: &Path) -> Result<()> {
        sandbox::allow(folder)?;
        let at = folder.display().to_string();
        let w = sandbox::start(
            exe,
            "--test-threads=4 --skip junctions", /* they are made by another program */
            &[
                ("TMP", at.clone()),
                ("TEMP", at),
                ("RUST_BACKTRACE", "1".into()),
            ],
        )?;
        for l in BufReader::new(w.from.try_clone()?).lines() {
            println!("{}", l?);
        }
        w.wait();
        anyhow::ensure!(w.code() == 0, "ended with {:#x}", w.code());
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
