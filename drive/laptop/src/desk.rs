//! Talks to the desktop over a private socket: one JSON object on each line.
//!
//! It asks {"id":1,"do":"link","code":"…"} and gets {"id":1,"ok":…} or {"id":1,"no":"reason"}.
//! In between come {"say":"status"|"changed"|"clash"|"unsaved"|"trash"|"token",…}.
use crate::{App, remote::{Tell, locked}};
use bmc_drive_core::{
    client::State,
    names::Rel,
    proto::{Answer, Ask, Fault},
};
use serde_json::{Value, json};
use std::{os::unix::fs::PermissionsExt, path::Path, sync::Arc};
use tokio::{
    io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader},
    net::{UnixListener, UnixStream},
    sync::mpsc,
};

pub async fn serve(app: Arc<App>, at: &Path) -> anyhow::Result<()> {
    let _ = std::fs::remove_file(at);
    let l = UnixListener::bind(at)?;
    std::fs::set_permissions(at, std::fs::Permissions::from_mode(0o600))?;
    // SAFETY: always works and touches nothing.
    let me = unsafe { libc::getuid() };
    loop {
        let (s, _) = l.accept().await?;
        if s.peer_cred().is_ok_and(|c| c.uid() == me) {
            tokio::spawn(talk(app.clone(), s));
        }
    }
}

async fn talk(app: Arc<App>, s: UnixStream) {
    let (rx, mut tx) = s.into_split();
    let (out, mut lines) = mpsc::channel::<Value>(256);
    let mut hear = app.remote.tell.subscribe();
    let mut want = app.want.subscribe();
    let writer = tokio::spawn(async move {
        while let Some(v) = lines.recv().await {
            if tx.write_all(format!("{v}\n").as_bytes()).await.is_err() {
                break;
            }
        }
    });
    let (o, a) = (out.clone(), app.clone());
    let teller = tokio::spawn(async move {
        let _ = o.send(json!({"say": "token"})).await;
        let _ = o.send(status(&a)).await;
        loop {
            let v = tokio::select! {
                t = hear.recv() => match t {
                    Ok(Tell::Changed(folder)) => json!({"say": "changed", "folder": folder}),
                    Ok(Tell::Clash { path, copy, by }) => json!({"say": "clash", "path": path, "copy": copy, "by": by}),
                    Ok(Tell::Unsaved(path)) => json!({"say": "unsaved", "path": path}),
                    Ok(Tell::Trash) => json!({"say": "trash"}),
                    Ok(Tell::State | Tell::Kept | Tell::Projects) | Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => {
                        // Progress can come in a flood. A few times a second is enough.
                        tokio::time::sleep(std::time::Duration::from_millis(150)).await;
                        while matches!(hear.try_recv(), Ok(Tell::State | Tell::Kept | Tell::Projects)) {}
                        status(&a)
                    }
                    Err(_) => return,
                },
                w = want.recv() => match w {
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => return,
                    _ => json!({"say": "token"}),
                },
            };
            if o.send(v).await.is_err() {
                return;
            }
        }
    });
    let mut rx = BufReader::new(rx);
    loop {
        let mut line = String::new();
        match (&mut rx).take(64 << 10).read_line(&mut line).await {
            Ok(n) if n > 0 && line.ends_with('\n') => {}
            _ => break,
        }
        let Ok(q) = serde_json::from_str::<Value>(&line) else { break };
        let (app, out) = (app.clone(), out.clone());
        tokio::spawn(async move {
            let id = q["id"].clone();
            let r = match answer(&app, &q).await {
                Ok(v) => json!({"id": id, "ok": v}),
                Err(why) => json!({"id": id, "no": why}),
            };
            let _ = out.send(r).await;
        });
    }
    teller.abort();
    drop(out);
    let _ = writer.await;
}

pub fn status(app: &App) -> Value {
    let linked = locked(&app.link).clone();
    let (state, drive, person) = match (app.remote.state(), linked) {
        (None, _) | (_, None) => ("new", String::new(), String::new()),
        (Some(s), Some(l)) => {
            let s = match s {
                State::Off => "off",
                State::SignIn => "signin",
                State::WrongAccount => "account",
                State::Unlinked => "unlinked",
                State::On { .. } if !app.remote.plugged() => "unplugged",
                State::On { .. } => "on",
            };
            (s, l.drive, l.person)
        }
    };
    let (total, free) = app.remote.room();
    json!({
        "say": "status", "state": state, "drive": drive, "person": person, "at": app.mount, "total": total, "free": free,
        "people": *locked(&app.remote.people), "direct": app.remote.drive().is_some_and(|d| d.direct()), "kept": app.remote.kept.progress(), "lost": app.remote.kept.lost(),
    })
}

fn why(f: Fault) -> &'static str {
    match f {
        Fault::NotFound => "gone",
        Fault::Full => "full",
        Fault::Busy => "busy",
        Fault::Off => "off",
        Fault::DriveGone => "unplugged",
        Fault::SignIn | Fault::WrongAccount => "signin",
        _ => "failed",
    }
}

async fn answer(app: &Arc<App>, q: &Value) -> Result<Value, &'static str> {
    let text = |k: &str| q[k].as_str().unwrap_or_default().to_owned();
    let path = || Rel::parse(q["path"].as_str().unwrap_or("..")).map_err(|_| "failed");
    match q["do"].as_str().unwrap_or_default() {
        "status" => Ok(status(app)),
        "token" => {
            app.token.put(text("token"));
            if let Some(d) = app.remote.drive() {
                d.hurry();
            }
            Ok(json!(true))
        }
        "link" => app.link_with(&text("code"), &text("laptop")).await.map(|_| status(app)),
        "unlink" => {
            app.unlink().await;
            Ok(status(app))
        }
        "retry" => {
            if let Some(d) = app.remote.drive() {
                d.hurry();
            }
            Ok(json!(true))
        }
        "delete" => {
            let p = path()?;
            app.remote.ask(Ask::Delete { path: p.to_string(), empty_only: false }).await.map_err(why)?;
            app.remote.touched(&p);
            app.remote.unsee(&p);
            let _ = app.remote.tell.send(Tell::Changed(p.parent().to_string()));
            Ok(json!(true))
        }
        "trash" => match app.remote.ask(Ask::Trash).await.map_err(why)? {
            Answer::Trash(t) => serde_json::to_value(t).map_err(|_| "failed"),
            _ => Err("failed"),
        },
        "back" => match app.remote.ask(Ask::PutBack { id: text("item") }).await.map_err(why)? {
            Answer::Saved { path, .. } => {
                app.remote.forget_lists(None);
                Ok(json!(path))
            }
            _ => Err("failed"),
        },
        "keep" => {
            app.remote.kept.choose(&path()?, q["on"].as_bool().unwrap_or(false));
            let _ = app.remote.tell.send(Tell::Kept);
            Ok(json!(true))
        }
        "both" => {
            app.remote.ask(Ask::SetProject { path: path()?.to_string(), on: q["on"].as_bool().unwrap_or(false) }).await.map_err(why)?;
            Ok(json!(true))
        }
        "restore" => {
            let r = if q["on"].as_bool().unwrap_or(false) { app.remote.kept.put_back(&app.remote).await.map_err(why) } else { app.remote.kept.let_go(); Ok(()) };
            let _ = app.remote.tell.send(Tell::State);
            r.map(|_| json!(true))
        }
        _ => Err("failed"),
    }
}
