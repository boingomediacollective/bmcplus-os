//! Joins what every app plays to the stream that is shared, except this call: otherwise the other side
//! would hear itself.
use anyhow::{Context, Result};
use serde_json::Value;
use std::{collections::HashMap, time::Duration};
use tokio::process::Command;

pub const SHARE: &str = "bmcos-share";
/// What our own streams are called.
pub const OURS: &str = "bmcOS call";

/// Pairs of ports to join, from what `pw-dump` says.
fn plan(all: &[Value]) -> Vec<(u64, u64)> {
    let text = |v: &Value, k: &str| v["info"]["props"][k].as_str().unwrap_or_default().to_string();
    let number = |v: &Value| v.as_u64().or_else(|| v.as_str()?.parse().ok());
    let kind = |v: &Value, k: &str| v["type"].as_str().is_some_and(|t| t.ends_with(k));
    let nodes: HashMap<u64, &Value> = all.iter().filter(|v| kind(v, ":Node")).filter_map(|v| Some((v["id"].as_u64()?, v))).collect();
    let mut ports: HashMap<u64, Vec<(u64, String)>> = HashMap::new();
    for p in all.iter().filter(|v| kind(v, ":Port")) {
        let (Some(id), Some(node)) = (p["id"].as_u64(), number(&p["info"]["props"]["node.id"])) else { continue };
        ports.entry(node).or_default().push((id, text(p, "audio.channel")));
    }
    let joined: Vec<(u64, u64)> = all.iter().filter(|v| kind(v, ":Link")).filter_map(|l| Some((l["info"]["output-port-id"].as_u64()?, l["info"]["input-port-id"].as_u64()?))).collect();
    let Some((share, _)) = nodes.iter().find(|(_, n)| text(n, "node.name") == SHARE) else { return vec![] };
    let into = ports.get(share).cloned().unwrap_or_default();
    let mut out = vec![];
    for (id, n) in &nodes {
        if text(n, "media.class") != "Stream/Output/Audio" || [text(n, "application.name"), text(n, "node.name")].contains(&OURS.to_string()) {
            continue;
        }
        for (from, side) in ports.get(id).into_iter().flatten() {
            // One channel, or an unusual one, goes to both sides.
            for (to, _) in into.iter().filter(|(_, s)| s == side || !["FL", "FR"].contains(&side.as_str())) {
                if !joined.contains(&(*from, *to)) {
                    out.push((*from, *to));
                }
            }
        }
    }
    out.sort();
    out
}

/// Keeps joining, because apps come and go. Stops when it is dropped.
pub async fn keep() {
    loop {
        if let Err(e) = once().await {
            log::warn!("sharing sound: {e:#}");
        }
        tokio::time::sleep(Duration::from_millis(1500)).await;
    }
}

async fn once() -> Result<()> {
    let out = Command::new("pw-dump").output().await.context("pw-dump")?;
    let all: Vec<Value> = serde_json::from_slice(&out.stdout).context("pw-dump said something else")?;
    for (from, to) in plan(&all) {
        Command::new("pw-link").args([from.to_string(), to.to_string()]).output().await?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn every_app_but_the_call_is_shared() {
        let node = |id: u64, name: &str, class: &str| json!({"id": id, "type": "PipeWire:Interface:Node", "info": {"props": {"node.name": name, "application.name": name, "media.class": class}}});
        let port = |id: u64, node: u64, side: &str| json!({"id": id, "type": "PipeWire:Interface:Port", "info": {"props": {"node.id": node, "audio.channel": side}}});
        let mut all = vec![
            node(1, SHARE, "Stream/Input/Audio"), node(2, "Brave", "Stream/Output/Audio"), node(3, OURS, "Stream/Output/Audio"), node(4, "Mono", "Stream/Output/Audio"), node(5, "speakers", "Audio/Sink"),
            port(11, 1, "FL"), port(12, 1, "FR"), port(21, 2, "FL"), port(22, 2, "FR"), port(31, 3, "FL"), port(41, 4, "MONO"), port(51, 5, "FL"),
        ];
        assert_eq!(plan(&all), [(21, 11), (22, 12), (41, 11), (41, 12)]);
        all.push(json!({"id": 9, "type": "PipeWire:Interface:Link", "info": {"output-port-id": 21, "input-port-id": 11}}));
        assert_eq!(plan(&all), [(22, 12), (41, 11), (41, 12)]);
        assert!(plan(&all[1..]).is_empty());
    }
}
