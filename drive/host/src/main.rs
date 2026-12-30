//! BMC+ Share: the PC's side of the shared drive.
#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]
mod app;
#[cfg(all(windows, feature = "pretend"))]
mod peek;
mod platform;
#[cfg(windows)]
mod install;
#[cfg(windows)]
mod sandbox;
#[cfg(windows)]
mod window;
mod worker;

fn main() -> anyhow::Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("--worker") => worker::run(),
        #[cfg(all(windows, feature = "pretend"))]
        Some("--peek") => peek::peek(),
        #[cfg(all(windows, feature = "pretend"))]
        Some("--try-sandbox") => peek::try_sandbox(args[1].as_ref(), &args[2..]),
        #[cfg(feature = "pretend")]
        Some("--headless") => headless(args[1].as_ref()),
        #[cfg(windows)]
        _ => window::main(&args),
        #[cfg(not(windows))]
        _ => anyhow::bail!("the window is only for Windows"),
    }
}

/// Tests: clicks come in as lines, and what the window would show goes out as lines.
#[cfg(feature = "pretend")]
fn headless(at: &std::path::Path) -> anyhow::Result<()> {
    let (send, hear) = std::sync::mpsc::channel();
    let app = app::App::new(at, send.clone(), |v| println!("{v}"))?;
    clock(send.clone());
    std::thread::spawn(move || {
        for l in std::io::stdin().lines().map_while(Result::ok) {
            let _ = send.send(app::Msg::Ui(l));
        }
        let _ = send.send(app::Msg::Ui(r#"{"do":"quit"}"#.into()));
    });
    app.run(hear);
    Ok(())
}

fn clock(send: std::sync::mpsc::Sender<app::Msg>) {
    std::thread::spawn(move || {
        while send.send(app::Msg::Tick).is_ok() {
            std::thread::sleep(std::time::Duration::from_secs(3));
        }
    });
}
