//! BMC+ Share: the PC's side of the shared drive.
#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]
#[cfg(all(windows, feature = "pretend"))]
mod peek;
#[cfg(windows)]
mod sandbox;
mod worker;

fn main() -> anyhow::Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("--worker") => worker::run(),
        #[cfg(all(windows, feature = "pretend"))]
        Some("--peek") => peek::peek(),
        #[cfg(all(windows, feature = "pretend"))]
        Some("--try-sandbox") => peek::try_sandbox(args[1].as_ref(), &args[2..]),
        _ => anyhow::bail!("the window is only for Windows"),
    }
}
