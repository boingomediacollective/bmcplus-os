//! How the two ends find each other.
use anyhow::{Context, Result};
use iroh::{
    Endpoint, EndpointAddr, EndpointId, RelayMode, SecretKey,
    endpoint::{QuicTransportConfig, presets},
};
use std::{path::PathBuf, sync::Arc, time::Duration};

/// Bytes of sound and picture that may wait to be sent.
pub const LATE: usize = 128 << 10;

#[derive(Clone, Debug, Default)]
pub enum Net {
    /// Straight to each other when possible, else encrypted through a relay.
    #[default]
    Anywhere,
    /// The same with our own relay.
    Relay(String),
    /// Tests: no internet, addresses in a folder.
    Pretend(PathBuf),
}

impl Net {
    /// From settings. "pretend:" is only understood in test builds.
    pub fn read(s: &str) -> Result<Self> {
        if s.is_empty() {
            return Ok(Net::Anywhere);
        }
        #[cfg(any(test, feature = "pretend"))]
        if let Some(p) = s.strip_prefix("pretend:") {
            return Ok(Net::Pretend(p.into()));
        }
        anyhow::ensure!(s.starts_with("https://"), "a relay address starts with https://");
        Ok(Net::Relay(s.into()))
    }

    pub async fn endpoint(&self, key: SecretKey, alpn: &[u8]) -> Result<Endpoint> {
        let quic = QuicTransportConfig::builder()
            .keep_alive_interval(Duration::from_secs(5))
            .max_idle_timeout(Some(Duration::from_secs(20).try_into()?))
            .max_concurrent_bidi_streams(8u32.into())
            .max_concurrent_uni_streams(1u32.into())
            .stream_receive_window((2u32 << 20).into())
            .receive_window((8u32 << 20).into())
            .send_window(8 << 20)
            // What waits here is late already: a call would rather lose it.
            .datagram_send_buffer_size(LATE)
            // Goes by how fast the network really is. The usual way slows to a crawl when Wi-Fi drops pieces.
            .congestion_controller_factory(Arc::new(noq_proto::congestion::Bbr3Config::default()))
            .build();
        let b = match self {
            Net::Anywhere => Endpoint::builder(presets::N0),
            Net::Relay(url) => Endpoint::builder(presets::N0).relay_mode(RelayMode::custom([url.parse().context("relay address")?])),
            Net::Pretend(_) => Endpoint::builder(presets::Minimal).relay_mode(RelayMode::Disabled),
        };
        let ep = b.secret_key(key).alpns(vec![alpn.to_vec()]).transport_config(quic).bind().await?;
        if let Net::Pretend(book) = self {
            std::fs::create_dir_all(book)?;
            let port = ep.bound_sockets().iter().find(|a| a.is_ipv4()).context("no socket")?.port();
            let host: std::net::IpAddr = std::env::var("BMC_TALK_HOST").ok().and_then(|h| h.parse().ok()).unwrap_or([127, 0, 0, 1].into());
            let addr = EndpointAddr::new(ep.id()).with_ip_addr((host, port).into());
            std::fs::write(book.join(ep.id().to_string()), serde_json::to_vec(&addr)?)?;
        }
        Ok(ep)
    }

    pub fn find(&self, id: EndpointId) -> EndpointAddr {
        if let Net::Pretend(book) = self
            && let Some(a) = std::fs::read(book.join(id.to_string())).ok().and_then(|b| serde_json::from_slice(&b).ok())
        {
            return a;
        }
        EndpointAddr::new(id)
    }
}
