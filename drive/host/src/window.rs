//! The window, and the plus by the clock that stays when the window is closed.
use crate::{app, install};
use anyhow::{Context, Result};
use std::{
    borrow::Cow,
    sync::{Arc, Mutex, mpsc},
};
use tao::{
    dpi::LogicalSize,
    event::{Event, WindowEvent},
    event_loop::{ControlFlow, EventLoopBuilder},
    window::{Icon, Theme, WindowBuilder},
};
use tray_icon::{
    MouseButton, TrayIconBuilder, TrayIconEvent,
    menu::{Menu, MenuEvent, MenuItem, PredefinedMenuItem},
};
use windows::{
    Win32::{
        Foundation::{ERROR_ALREADY_EXISTS, GetLastError, HANDLE, WAIT_OBJECT_0},
        System::Threading::{CreateEventW, CreateMutexW, INFINITE, SetEvent, WaitForMultipleObjects},
    },
    core::{PCWSTR, w},
};
use wry::{WebContext, WebViewBuilder, http::Response};

enum Say {
    Draw(String),
    Show,
    Quit,
    Menu(String),
}

/// Two bells any second copy of the program can ring: come to the front, and stop.
fn bells() -> Result<[HANDLE; 2]> {
    let bell = |n: PCWSTR| {
        // SAFETY: constant names; the handles stay open as long as the program runs.
        unsafe { CreateEventW(None, false, false, n) }
    };
    Ok([bell(w!(r"Local\BMCPlusShare.Show"))?, bell(w!(r"Local\BMCPlusShare.Quit"))?])
}
fn ring(h: HANDLE) {
    // SAFETY: an open event.
    let _ = unsafe { SetEvent(h) };
}
/// True for the first copy.
fn only_one() -> Result<bool> {
    // SAFETY: a constant name; kept until the program ends.
    unsafe {
        CreateMutexW(None, true, w!(r"Local\BMCPlusShare.One"))?;
        Ok(GetLastError() != ERROR_ALREADY_EXISTS)
    }
}

pub fn main(args: &[String]) -> Result<()> {
    if let Some(at) = install::settings().ok().filter(|p| std::fs::create_dir_all(p).is_ok()) {
        let log = std::fs::File::create(at.join("log.txt"));
        if let Ok(f) = log {
            env_logger::Builder::new().filter_level(log::LevelFilter::Warn).target(env_logger::Target::Pipe(Box::new(f))).init();
        }
    }
    let r = start(args);
    if let Err(e) = &r {
        log::error!("{e:#}");
        install::sorry(&format!("{e:#}"));
    }
    r
}

fn start(args: &[String]) -> Result<()> {
    let has = |a: &str| args.iter().any(|x| x == a);
    let [show, quit] = bells()?;
    if has("--uninstall") {
        if has("--yes") || install::ask("Remove BMC+ Share from this PC? The laptops won’t reach the drive anymore, but everything on the drive stays.") {
            ring(quit);
            std::thread::sleep(std::time::Duration::from_secs(2));
            install::uninstall()?;
        }
        return Ok(());
    }
    if !install::installed() && !has("--here") {
        if has("--yes") || install::ask("Install BMC+ Share on this PC? It shares one folder on a drive you pick with your linked bmcOS laptops.") {
            ring(quit);
            let exe = install::install()?;
            std::process::Command::new(exe).spawn().context("The installed program didn’t start")?;
        }
        return Ok(());
    }
    if !only_one()? {
        ring(show);
        return Ok(());
    }

    let events = EventLoopBuilder::<Say>::with_user_event().build();
    let ring_in = events.create_proxy();
    let bells = [show.0 as usize, quit.0 as usize];
    std::thread::spawn(move || {
        let h = bells.map(|b| HANDLE(b as *mut _));
        loop {
            // SAFETY: both stay open as long as the program runs.
            let which = unsafe { WaitForMultipleObjects(&h, false, INFINITE) };
            if ring_in.send_event(if which == WAIT_OBJECT_0 { Say::Show } else { Say::Quit }).is_err() {
                return;
            }
        }
    });

    let (send, hear) = mpsc::channel();
    let out = events.create_proxy();
    let at = install::settings()?;
    // In its own thread, which also is the one that keeps the PC awake.
    let (tell, start) = (send.clone(), at.clone());
    let (ready, is_ready) = mpsc::channel();
    let brain = std::thread::spawn(move || match app::App::new(&start, tell, move |v| drop(out.send_event(Say::Draw(v.to_string())))) {
        Ok(a) => {
            let _ = ready.send(Ok(()));
            a.run(hear);
        }
        Err(e) => drop(ready.send(Err(e))),
    });
    is_ready.recv().context("BMC+ Share stopped while starting")??;
    crate::clock(send.clone());

    let icon = include_bytes!("../ui/tray.rgba").to_vec();
    // Small screens: leave room for the taskbar.
    let tall = events.primary_monitor().map_or(760.0, |m| (m.size().to_logical::<f64>(m.scale_factor()).height - 90.0).clamp(480.0, 760.0));
    let window = WindowBuilder::new()
        .with_title("BMC+ Share")
        .with_inner_size(LogicalSize::new(460.0, tall))
        .with_min_inner_size(LogicalSize::new(400.0, 480.0))
        .with_theme(Some(Theme::Dark))
        .with_window_icon(Some(Icon::from_rgba(icon.clone(), 32, 32)?))
        .with_visible(!has("--quiet"))
        .build(&events)?;
    let mut web = WebContext::new(Some(at.join("window")));
    let clicks = send.clone();
    let view = WebViewBuilder::new_with_web_context(&mut web)
        .with_background_color((16, 20, 31, 255))
        .with_custom_protocol("bmc".into(), |_, q| page(q.uri().path()))
        .with_url("bmc://localhost/")
        .with_ipc_handler(move |m| drop(clicks.send(app::Msg::Ui(m.into_body()))))
        // Only its own page, whatever happens in it.
        .with_navigation_handler(|u| u.starts_with("http://bmc.localhost/") || u.starts_with("bmc://localhost/"))
        .with_new_window_req_handler(|_, _| wry::NewWindowResponse::Deny)
        .with_download_started_handler(|_, _| false)
        .with_devtools(false)
        .build(&window)
        .context("The window needs Microsoft Edge WebView2, which comes with Windows 11 and with Windows 10 updates. Get it from Microsoft, then open BMC+ Share again")?;

    let menu = Menu::new();
    let pause = MenuItem::with_id("pause", "Safely remove the drive", true, None);
    menu.append_items(&[&MenuItem::with_id("show", "Open BMC+ Share", true, None), &pause, &PredefinedMenuItem::separator(), &MenuItem::with_id("quit", "Quit and stop sharing", true, None)])?;
    let tray = TrayIconBuilder::new().with_menu(Box::new(menu)).with_menu_on_left_click(false).with_tooltip("BMC+ Share").with_icon(tray_icon::Icon::from_rgba(icon, 32, 32)?).build()?;
    let (a, b) = (Mutex::new(events.create_proxy()), events.create_proxy());
    MenuEvent::set_event_handler(Some(Arc::new(move |e: MenuEvent| {
        if let Ok(a) = a.lock() {
            let _ = a.send_event(Say::Menu(e.id.0));
        }
    })));
    TrayIconEvent::set_event_handler(Some(move |e| {
        if matches!(e, TrayIconEvent::Click { button: MouseButton::Left, .. }) {
            let _ = b.send_event(Say::Show);
        }
    }));

    let mut brain = Some(brain);
    let mut paused = false;
    events.run(move |e, _, flow| {
        *flow = ControlFlow::Wait;
        let front = || {
            window.set_visible(true);
            window.set_minimized(false);
            window.set_focus();
        };
        match e {
            Event::WindowEvent { event: WindowEvent::CloseRequested, .. } => window.set_visible(false),
            Event::UserEvent(Say::Draw(v)) => {
                let now: serde_json::Value = serde_json::from_str(&v).unwrap_or_default();
                paused = now["state"] == "paused";
                pause.set_text(if paused { "Share the drive again" } else { "Safely remove the drive" });
                pause.set_enabled(now["state"] != "new");
                let _ = tray.set_tooltip(Some(match now["state"].as_str() {
                    Some("on") => "BMC+ Share: the drive is shared",
                    Some("paused") => "BMC+ Share: paused",
                    Some("unplugged") => "BMC+ Share: the drive isn’t plugged in",
                    _ => "BMC+ Share",
                }));
                // JSON from serde_json is safe as a script value, apart from these two line ends in old engines.
                let v = v.replace('\u{2028}', "\\u2028").replace('\u{2029}', "\\u2029");
                let _ = view.evaluate_script(&format!("window.show && show({v})"));
            }
            Event::UserEvent(Say::Show) => front(),
            Event::UserEvent(Say::Menu(id)) => match id.as_str() {
                "show" => front(),
                "pause" => drop(send.send(app::Msg::Ui(format!(r#"{{"do":"pause","on":{}}}"#, !paused)))),
                _ => *flow = quit_now(&send, &mut brain),
            },
            Event::UserEvent(Say::Quit) => *flow = quit_now(&send, &mut brain),
            _ => {}
        }
    })
}

fn quit_now(send: &mpsc::Sender<app::Msg>, brain: &mut Option<std::thread::JoinHandle<()>>) -> ControlFlow {
    let _ = send.send(app::Msg::Ui(r#"{"do":"quit"}"#.into()));
    if let Some(b) = brain.take() {
        let _ = b.join();
    }
    ControlFlow::Exit
}

fn page(path: &str) -> Response<Cow<'static, [u8]>> {
    macro_rules! ui {
        ($f:literal) => {
            include_bytes!(concat!("../ui/", $f)).as_slice()
        };
    }
    let (kind, body) = match path {
        "/" => ("text/html", ui!("index.html")),
        "/style.css" => ("text/css", ui!("style.css")),
        "/app.js" => ("text/javascript", ui!("app.js")),
        "/logo.svg" => ("image/svg+xml", ui!("logo.svg")),
        "/plus.webp" => ("image/webp", ui!("plus.webp")),
        "/geist-regular.ttf" => ("font/ttf", ui!("geist-regular.ttf")),
        "/geist-medium.ttf" => ("font/ttf", ui!("geist-medium.ttf")),
        "/geist-semibold.ttf" => ("font/ttf", ui!("geist-semibold.ttf")),
        _ => ("", [].as_slice()),
    };
    let mut r = Response::new(Cow::Borrowed(body));
    if body.is_empty() {
        *r.status_mut() = wry::http::StatusCode::NOT_FOUND;
    } else if let Ok(k) = kind.parse() {
        r.headers_mut().insert("content-type", k);
    }
    r
}
