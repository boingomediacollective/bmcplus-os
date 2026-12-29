//! The part that talks to the internet and touches the folder. It runs as its own process with as
//! little power as Windows can give it, and only knows what the window tells it over a pipe.
use anyhow::{Context, Result};
use bmc_drive_core::{
    account::{BmcPlus, LIVE},
    host::{Host, Notice, Saved},
    net::Net,
};
use serde::{Deserialize, Serialize};
use std::sync::Arc;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};

#[derive(Serialize, Deserialize)]
pub struct Start {
    pub saved: Saved,
    #[serde(default)]
    pub net: String,
    #[serde(default)]
    pub paused: bool,
    /// Tests only: a pretend BMC+ on this computer.
    #[serde(default)]
    pub api: String,
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(tag = "do", rename_all = "snake_case")]
pub enum Order {
    MakeCode { person: String, lasting: bool },
    DropCode { code: String },
    Unlink { id: String },
    Pause { on: bool },
    EmptyTrash,
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Report {
    Ready,
    Code(String),
    Notice(Notice),
    Problem(String),
}

pub fn run() -> Result<()> {
    env_logger::Builder::new().filter_level(log::LevelFilter::Warn).parse_filters(&std::env::var("BMC_DRIVE_LOG").unwrap_or_default()).init();
    let rt = tokio::runtime::Builder::new_multi_thread().enable_all().build()?;
    let r = rt.block_on(work());
    // Reading the pipe can't be interrupted, so don't wait for it.
    rt.shutdown_background();
    r
}

async fn say(out: &mut tokio::io::Stdout, r: &Report) -> Result<()> {
    out.write_all(format!("{}\n", serde_json::to_string(r)?).as_bytes()).await?;
    out.flush().await?;
    Ok(())
}

async fn work() -> Result<()> {
    let mut orders = BufReader::new(tokio::io::stdin()).lines();
    let mut out = tokio::io::stdout();
    let first = orders.next_line().await?.context("no start")?;
    let s: Start = serde_json::from_str(&first)?;
    let api = if cfg!(feature = "pretend") && !s.api.is_empty() { s.api.as_str() } else { LIVE };
    let (host, mut hear) = Host::start(s.saved, Net::read(&s.net)?, Arc::new(BmcPlus::new(api)?)).await?;
    if s.paused {
        host.pause(true);
    }
    say(&mut out, &Report::Ready).await?;
    loop {
        tokio::select! {
            n = hear.recv() => match n {
                Some(n) => say(&mut out, &Report::Notice(n)).await?,
                None => break,
            },
            l = orders.next_line() => {
                // The window closed: stop too.
                let Some(l) = l? else { break };
                let Ok(o) = serde_json::from_str::<Order>(&l) else { continue };
                match o {
                    Order::MakeCode { person, lasting } => {
                        let r = match host.make_code(&person, lasting) {
                            Ok(c) => Report::Code(c),
                            Err(e) => Report::Problem(e.to_string()),
                        };
                        say(&mut out, &r).await?;
                    }
                    Order::DropCode { code } => host.drop_code(&code),
                    Order::Unlink { id } => host.unlink(&id),
                    Order::Pause { on } => {
                        let h = host.clone();
                        tokio::task::spawn_blocking(move || h.pause(on)).await?;
                    }
                    Order::EmptyTrash => {
                        let h = host.clone();
                        tokio::task::spawn_blocking(move || { if let Err(e) = h.empty_trash() { log::warn!("trash: {e}"); } });
                    }
                }
            }
        }
    }
    host.stop().await;
    Ok(())
}
