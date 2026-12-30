//! Who is this? The PC asks BMC+ itself, with the visitor's own key, so a made-up, expired or
//! signed-out one never passes. Nothing on BMC+ is changed.
use crate::proto::Fault;
use serde::Deserialize;
use std::{future::Future, pin::Pin, time::Duration};

#[derive(Clone, Debug, PartialEq)]
pub struct Founder {
    pub id: String,
    /// Seconds the answer may be relied on.
    pub good_for: u64,
}

pub trait Accounts: Send + Sync + 'static {
    fn check<'a>(&'a self, token: &'a str) -> Pin<Box<dyn Future<Output = Result<Founder, Fault>> + Send + 'a>>;
}

pub const LIVE: &str = "https://cssqsnvwiqndjyfnrnax.supabase.co";
/// Names the app to BMC+. Public by design.
const APP: &str = "sb_publishable_7kfZaqXGS1bhd-tHnDjDZg_UYa-4ucW";
/// How long one answer counts. Short, so signing out everywhere shuts a stolen laptop out soon.
const RECHECK: u64 = 15 * 60;

pub struct BmcPlus {
    base: String,
    http: reqwest::Client,
}

impl BmcPlus {
    pub fn new(base: &str) -> anyhow::Result<Self> {
        let pretend = base.strip_prefix("http://127.0.0.1:").is_some_and(|p| p.parse::<u16>().is_ok());
        anyhow::ensure!(base == LIVE || pretend, "only BMC+ or a pretend one on this computer");
        let mut http = reqwest::Client::builder().timeout(Duration::from_secs(15)).redirect(reqwest::redirect::Policy::none());
        if pretend {
            http = http.no_proxy();
        }
        Ok(Self { base: base.to_owned(), http: http.build()? })
    }

    async fn get<T: serde::de::DeserializeOwned>(&self, path: &str, token: &str) -> Result<T, Fault> {
        let r = self.http.get(format!("{}{path}", self.base)).header("apikey", APP).bearer_auth(token).send().await.map_err(|e| {
            log::warn!("BMC+ didn't answer: {}", e.without_url());
            Fault::Failed
        })?;
        match r.status().as_u16() {
            200 => r.json().await.map_err(|_| Fault::Failed),
            408 | 429 => Err(Fault::Failed), // busy, which says nothing about the key
            400..=499 => Err(Fault::SignIn),
            _ => Err(Fault::Failed),
        }
    }
}

#[derive(Deserialize)]
struct User {
    id: String,
}
#[derive(Deserialize)]
struct Profile {
    role: Option<String>,
}

/// A BMC+ key is three pieces of base64url. Anything else isn't sent anywhere.
pub fn looks_like_key(t: &str) -> bool {
    t.len() < 8192 && t.split('.').count() == 3 && t.bytes().all(|b| b.is_ascii_alphanumeric() || b"-_.=".contains(&b))
}

impl Accounts for BmcPlus {
    fn check<'a>(&'a self, token: &'a str) -> Pin<Box<dyn Future<Output = Result<Founder, Fault>> + Send + 'a>> {
        Box::pin(async move {
            if !looks_like_key(token) {
                return Err(Fault::SignIn);
            }
            let user: User = self.get("/auth/v1/user", token).await?;
            if user.id.len() != 36 || !user.id.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-') {
                return Err(Fault::Failed);
            }
            let p: Vec<Profile> = self.get(&format!("/rest/v1/profiles?id=eq.{}&select=role", user.id), token).await?;
            if p.first().and_then(|p| p.role.as_deref()) != Some("admin") {
                return Err(Fault::WrongAccount);
            }
            Ok(Founder { id: user.id, good_for: RECHECK })
        })
    }
}
