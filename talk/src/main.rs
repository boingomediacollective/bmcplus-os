//! bmc-talk: messages, calls, screen sharing and helping between the two founders' laptops.
//! The desktop starts it, writes one JSON line for each wish and reads one for each thing that happens.
mod book;
mod core;
mod frames;
mod link;
mod media;
mod net;
mod patch;
mod wire;

use anyhow::{Context, Result};
use std::path::PathBuf;
use tokio::{
    io::{AsyncBufReadExt, AsyncWriteExt, BufReader},
    sync::mpsc::unbounded_channel,
};

fn main() -> Result<()> {
    env_logger::Builder::from_env(env_logger::Env::default().default_filter_or("warn,bmc_talk=info")).init();
    let arg = |name: &str| std::env::args().skip_while(|a| a != name).nth(1);
    let setup = core::Setup {
        dir: PathBuf::from(arg("--dir").context("--dir says where the conversation is kept")?),
        run: PathBuf::from(arg("--run").context("--run says where the pictures go")?),
        downloads: PathBuf::from(arg("--downloads").context("--downloads says where files go")?),
        name: arg("--name").unwrap_or_default(),
        net: net::Net::read(&std::env::var("BMC_TALK_NET").unwrap_or_default())?,
    };
    let rt = tokio::runtime::Builder::new_multi_thread().worker_threads(3).enable_all().build()?;
    let r = rt.block_on(async {
        let (ask, asks) = unbounded_channel();
        let (out, mut outs) = unbounded_channel::<serde_json::Value>();
        tokio::spawn(async move {
            let mut lines = BufReader::new(tokio::io::stdin()).lines();
            while let Ok(Some(l)) = lines.next_line().await {
                match serde_json::from_str(&l) {
                    Ok(d) => {
                        if ask.send(d).is_err() {
                            return;
                        }
                    }
                    Err(e) => log::warn!("not understood: {e}"),
                }
            }
        });
        let writer = tokio::spawn(async move {
            let mut o = tokio::io::stdout();
            while let Some(v) = outs.recv().await {
                if o.write_all(format!("{v}\n").as_bytes()).await.is_err() || o.flush().await.is_err() {
                    return;
                }
            }
        });
        let r = core::run(setup, asks, out).await;
        let _ = tokio::time::timeout(std::time::Duration::from_secs(1), writer).await;
        r
    });
    rt.shutdown_background(); // reading the input can't be stopped any other way
    r
}
