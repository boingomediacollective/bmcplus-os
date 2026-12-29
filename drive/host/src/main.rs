//! BMC+ Share: the PC's side of the shared drive.
#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]
mod worker;

fn main() -> anyhow::Result<()> {
    if std::env::args().nth(1).as_deref() == Some("--worker") {
        return worker::run();
    }
    anyhow::bail!("the window is only for Windows")
}
